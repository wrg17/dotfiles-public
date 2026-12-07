#!/usr/bin/env bats

# Claude Code shows exactly what zsh/.local/bin/statusline prints, and the
# fields it is fed are mostly optional. So the cases that matter are the absent
# ones: a payload missing a field must still produce a status line and exit 0.
#
# The script lives here rather than in the private ai-tools repo so a machine
# that cannot clone that repo still gets it; these tests moved with it.

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"

setup() {
  STATUSLINE="$REPO_ROOT/zsh/.local/bin/statusline"
  command -v jq >/dev/null || skip "jq not installed"
}

# Run the status line on a payload and strip the colour escapes, so the tests
# assert on content rather than on which shade of green a bar came out.
render() {
  printf '%s' "$1" | "$STATUSLINE" | sed $'s/\033\\[[0-9;]*m//g'
}

# `render` strips the colour escapes, so assertions about colour use this.
raw() {
  printf '%s' "$1" | "$STATUSLINE"
}

payload() {
  cat <<JSON
{ "cwd": "$1",
  "workspace": { "current_dir": "$1", "added_dirs": [] },
  "model": { "display_name": "Opus 5" },
  "effort": { "level": "high" },
  "output_style": { "name": "default" },
  "context_window": {
    "total_input_tokens": 380500,
    "context_window_size": 1000000,
    "used_percentage": 38.4
  },
  "cost": { "total_cost_usd": 1.2412, "total_duration_ms": 735000 } }
JSON
}

# ── The whole payload ───────────────────────────────────────────────────────

@test "statusline: a full payload renders both rows" {
  run render "$(payload "$BATS_TEST_TMPDIR")"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "statusline: row two reports model, effort, context and spend" {
  run render "$(payload "$BATS_TEST_TMPDIR")"
  [[ "${lines[1]}" == *"Opus 5"* ]]
  [[ "${lines[1]}" == *".high"* ]]
  # Tokens against the window the session actually has, not a hardcoded 200k,
  # and no percentage restating what the bar already shows.
  [[ "${lines[1]}" == *"380k/1M"* ]]
  [[ "${lines[1]}" != *"%"* ]]
  # 38% of ten cells, rounded: four filled, six empty.
  [[ "${lines[1]}" == *"▓▓▓▓░░░░░░"* ]]
  [[ "${lines[1]}" == *'$1.24'* ]]
  [[ "${lines[1]}" == *"12m"* ]]
}

@test "statusline: \$HOME in the path shows as ~" {
  run render "$(payload "$HOME")"
  [[ "${lines[0]}" == "~" ]]
}

# ── Missing and null fields ────────────────────────────────────────────────

@test "statusline: an empty payload still prints a row and exits 0" {
  run render '{}'
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  [[ "$output" == *"░░░░░░░░░░ 0/200k"* ]]
}

@test "statusline: null percentages early in a session read as zero" {
  run render '{"context_window":{"used_percentage":null,"current_usage":null},
               "model":{"display_name":"Opus 5"},"cost":{}}'
  [ "$status" -eq 0 ]
  [[ "$output" == *"Opus 5"* ]]
  [[ "$output" == *"░░░░░░░░░░"* ]]
}

@test "statusline: a payload with no cwd prints no empty first row" {
  # An absent directory used to leave a row holding nothing but colour codes.
  run render '{"model":{"display_name":"Opus 5"},"context_window":{"used_percentage":1}}'
  [ "${#lines[@]}" -eq 1 ]
  [[ "${lines[0]}" == *"Opus 5"* ]]
}

@test "statusline: an absent field does not shift the fields after it" {
  # Every field arrives through one separated jq line, so a missing one in the
  # middle must leave a hole rather than pull the rest forward.
  run render '{"workspace":{"current_dir":"/tmp"},"model":{"display_name":"Opus 5"},
               "cost":{"total_cost_usd":2.5,"total_duration_ms":1000}}'
  [ "$status" -eq 0 ]
  [[ "${lines[1]}" == *'$2.50'* ]]
  [[ "${lines[1]}" == *"1s"* ]]
}

# ── Git state ──────────────────────────────────────────────────────────────

@test "statusline: a repo contributes branch, staged and unstaged counts" {
  cd "$BATS_TEST_TMPDIR"
  git init -q .
  git config user.email test@example.com
  git config user.name test
  printf 'one\n' >tracked.txt
  git add tracked.txt
  git commit -q -m init
  printf 'two\n' >>tracked.txt
  git add tracked.txt
  printf 'three\n' >>tracked.txt

  run render "$(payload "$BATS_TEST_TMPDIR")"
  [[ "${lines[0]}" == *"+1"* ]]
  [[ "${lines[0]}" == *"~1"* ]]
}

@test "statusline: a detached HEAD shows a commit instead of (detached)" {
  cd "$BATS_TEST_TMPDIR"
  git init -q .
  git config user.email test@example.com
  git config user.name test
  git commit -q --allow-empty -m init
  git checkout -q --detach HEAD

  run render "$(payload "$BATS_TEST_TMPDIR")"
  [[ "${lines[0]}" != *"detached"* ]]
  [[ "${lines[0]}" == *"$(git rev-parse --short HEAD)"* ]]
}

@test "statusline: a directory outside any repo gets no git segment" {
  run render "$(payload "$BATS_TEST_TMPDIR")"
  [ "$status" -eq 0 ]
  # Segments are joined with two spaces, so a row ending in the path's own leaf
  # has nothing appended after it. Asserting on the whole path instead would
  # depend on $TMPDIR being short enough to escape short_path's elision.
  [[ "${lines[0]}" == *"${BATS_TEST_TMPDIR##*/}" ]]
}

# ── Things worth noticing ──────────────────────────────────────────────────

@test "statusline: a non-default output style is shown, the default is not" {
  run render '{"output_style":{"name":"explanatory"},"model":{"display_name":"X"}}'
  [[ "$output" == *"style:explanatory"* ]]
  run render '{"output_style":{"name":"default"},"model":{"display_name":"X"}}'
  [[ "$output" != *"style:"* ]]
}

@test "statusline: fast mode and a worktree are flagged" {
  run render '{"fast_mode":true,"worktree":{"name":"my-feature"},
               "workspace":{"current_dir":"/tmp"},"model":{"display_name":"X"}}'
  [[ "${lines[0]}" == *"wt:my-feature"* ]]
  [[ "${lines[1]}" == *"fast"* ]]
}

@test "statusline: an open PR shows its number and review state" {
  run render '{"pr":{"number":42,"review_state":"changes_requested"},
               "workspace":{"current_dir":"/tmp"},"model":{"display_name":"X"}}'
  [[ "${lines[0]}" == *"PR #42"* ]]
  run render '{"pr":{"number":7,"kind":"mr","review_state":"draft"},
               "workspace":{"current_dir":"/tmp"},"model":{"display_name":"X"}}'
  [[ "${lines[0]}" == *"MR !7"* ]]
  [[ "${lines[0]}" == *"draft"* ]]
}

@test "statusline: the bar is graded green, yellow then red as it fills" {
  [[ "$(raw '{"context_window":{"used_percentage":9}}')" == *$'\033[32m'* ]]
  [[ "$(raw '{"context_window":{"used_percentage":70}}')" == *$'\033[33m'* ]]
  [[ "$(raw '{"context_window":{"used_percentage":92}}')" == *$'\033[31m'* ]]
}

@test "statusline: the bar fills in proportion to the window used" {
  run render '{"context_window":{"used_percentage":92}}'
  [[ "$output" == *"▓▓▓▓▓▓▓▓▓░"* ]]
  run render '{"context_window":{"used_percentage":100}}'
  [[ "$output" == *"▓▓▓▓▓▓▓▓▓▓"* ]]
}
