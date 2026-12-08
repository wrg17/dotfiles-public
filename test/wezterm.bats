#!/usr/bin/env bats

# `run --separate-stderr` below needs 1.5.0; without this bats warns on it.
bats_require_minimum_version 1.5.0

REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
WEZTERM_CFG="$REPO_ROOT/wezterm/.config/wezterm/wezterm.lua"

# Functional tests — each one validates real behavior rather than asserting
# that a particular line exists in the config. UI preferences (cursor style,
# tab bar visibility, scrollback length, color scheme) aren't tested here;
# they catch only "I deleted my own line" which git diff already does.

@test "wezterm: config parses (valid Lua, all keys recognized)" {
  command -v wezterm >/dev/null || skip "wezterm not installed"
  run wezterm --config-file "$WEZTERM_CFG" ls-fonts --text "X"
  [ "$status" -eq 0 ]
}

@test "wezterm: configured font resolves with the expected family" {
  command -v wezterm >/dev/null || skip "wezterm not installed"
  fc-list 2>/dev/null | grep -qi 'FiraCode Nerd Font' \
    || skip "FiraCode Nerd Font not installed — run bootstrap/install-tools.sh"
  run wezterm --config-file "$WEZTERM_CFG" ls-fonts --text "X"
  [ "$status" -eq 0 ]
  # The family has to appear as a *resolved* font, not merely inside WezTerm's
  # "Unable to load a font specified by your font=..." warning, which quotes the
  # requested family straight back. This assertion was a bare substring match,
  # so it passed on that warning and reported the font as resolving on a machine
  # where it was not installed at all.
  [[ "$output" != *"Unable to load a font"* ]]
  [[ "$output" == *"FiraCode Nerd Font Mono"* ]]
}

@test "wezterm: ligatures render (== maps to equal_equal.liga glyph)" {
  command -v wezterm >/dev/null || skip "wezterm not installed"
  run wezterm --config-file "$WEZTERM_CFG" ls-fonts --text "=="
  [ "$status" -eq 0 ]
  [[ "$output" == *"equal_equal.liga"* ]]
}

# The file:line hyperlink rules are tested against ripgrep, not against a
# string in the config. WezTerm compiles hyperlink regexes with the Rust `regex`
# crate and so does ripgrep, so `rg` is the same engine WezTerm will use — which
# makes this a real check that a given reference becomes a link, not a check
# that a line of Lua is still present.
#
# The rules themselves are read out of the config by loading it under luajit
# with a stub `wezterm` module, so the test and the config cannot drift.
_dump_hyperlink_rules() {
  cat > "$BATS_TEST_TMPDIR/stub.lua" <<'LUA'
package.preload["wezterm"] = function()
  return {
    -- A sentinel rather than the real defaults: this test is about the rules
    -- wezterm.lua adds, and its position proves the defaults keep precedence.
    default_hyperlink_rules = function()
      return { { regex = "SENTINEL_DEFAULTS", format = "$0" } }
    end,
    font_with_fallback = function(t) return t end,
    font = function(t) return t end,
    on = function(name, fn) _G.HANDLERS = _G.HANDLERS or {}; _G.HANDLERS[name] = fn end,
    run_child_process = function() return false, "", "" end,
    background_child_process = function(argv) _G.SPAWNED = argv end,
    log_info = function() end,
    log_warn = function() end,
    log_error = function() end,
    -- Every action name resolves to itself, which is enough for a config that
    -- only stores them in a table for WezTerm to interpret later.
    action = setmetatable({}, { __index = function(_, k) return k end }),
  }
end
local config = dofile(os.getenv("WEZTERM_CFG"))
for _, rule in ipairs(config.hyperlink_rules) do
  io.write(rule.regex, "\n")
end
LUA
  WEZTERM_CFG="$WEZTERM_CFG" luajit "$BATS_TEST_TMPDIR/stub.lua"
}

@test "wezterm: WezTerm itself accepts the config (no error on stderr)" {
  command -v wezterm >/dev/null || skip "wezterm not installed"
  # The "config parses" test above cannot carry this. A malformed
  # hyperlink_rules regex makes WezTerm log an error, discard the whole config
  # and fall back to its defaults — while still exiting 0, so status alone sees
  # nothing wrong. Verified against a deliberately unbalanced paren.
  run --separate-stderr wezterm --config-file "$WEZTERM_CFG" ls-fonts --text "X"
  [ "$status" -eq 0 ]
  [[ "$stderr" != *"Error converting lua value"* ]] || { echo "$stderr"; return 1; }
  [[ "$stderr" != *"hyperlink_rules"* ]] || { echo "$stderr"; return 1; }
}

@test "wezterm: config exposes hyperlink rules with WezTerm's defaults first" {
  command -v luajit >/dev/null || skip "luajit not installed"
  run _dump_hyperlink_rules
  [ "$status" -eq 0 ]
  # Rule order is precedence in WezTerm. The defaults have to stay ahead of the
  # path rules or `https://host:443/x` gets claimed as a file named `host:443`.
  [[ "$(printf '%s\n' "$output" | head -1)" == "SENTINEL_DEFAULTS" ]]
  [ "$(printf '%s\n' "$output" | wc -l)" -eq 4 ]
}

# Walk the rules in order and return the first match, which is what WezTerm
# does. Passing every rule to one `rg` invocation instead would be wrong and
# quietly so: rg returns the leftmost match across the whole pattern set, so it
# reported `test/run.sh:12` as fully matched at a point when the rules actually
# resolved it to `/run.sh:12`. That false pass hid a real truncation bug.
_first_link() {
  local input="$1" r m
  for r in "${HYPERLINK_RULES[@]}"; do
    m=$(printf '%s\n' "$input" | rg --only-matching --no-line-number -e "$r" 2>/dev/null | head -1)
    [[ -n "$m" ]] && { printf '%s\n' "$m"; return 0; }
  done
  return 1
}

_load_rules() {
  HYPERLINK_RULES=()
  local line
  while IFS= read -r line; do
    [[ "$line" == "SENTINEL_DEFAULTS" ]] || HYPERLINK_RULES+=("$line")
  done < <(_dump_hyperlink_rules)
  [ "${#HYPERLINK_RULES[@]}" -gt 0 ]
}

@test "wezterm: paths, domains and filenames each match as the whole reference" {
  command -v luajit >/dev/null || skip "luajit not installed"
  command -v rg >/dev/null || skip "ripgrep not installed"
  _load_rules

  # Each case is "input<TAB>expected link span". The span matters as much as the
  # match: a rule that claims only `/run.sh:12` out of `test/run.sh:12` hands the
  # open-uri handler a path that does not resolve.
  local -a cases=(
    'src/main.rs:42	src/main.rs:42'
    'nvim/.config/nvim/init.lua:42	nvim/.config/nvim/init.lua:42'
    '/etc/zsh/.zshenv:114	/etc/zsh/.zshenv:114'
    'wezterm/.config/wezterm/wezterm.lua:9	wezterm/.config/wezterm/wezterm.lua:9'
    'see test/run.sh:135 for details	test/run.sh:135'
    'error in main.rs:42:8 here	main.rs:42:8'
    'Dockerfile.test:3	Dockerfile.test:3'
    # Bare domains, with and without a port or a path.
    'see google.com for details	google.com'
    'google.com:443	google.com:443'
    'www.google.com/search?q=x	www.google.com/search?q=x'
    # A path that happens to contain a domain-shaped segment stays a path.
    '/var/www/example.com/index.html:5	/var/www/example.com/index.html:5'
  )
  local c input want got
  for c in "${cases[@]}"; do
    input="${c%%$'\t'*}"
    want="${c##*$'\t'}"
    got=$(_first_link "$input") || got="<no match>"
    [[ "$got" == "$want" ]] || { echo "input='$input' want='$want' got='$got'"; return 1; }
  done
}

@test "wezterm: timestamps and version numbers are not mistaken for file:line" {
  command -v luajit >/dev/null || skip "luajit not installed"
  command -v rg >/dev/null || skip "ripgrep not installed"

  _load_rules
  local rules=() r
  for r in "${HYPERLINK_RULES[@]}"; do rules+=(-e "$r"); done

  # These all appear in ordinary terminal output. The bare-filename rule is the
  # loose one, and insisting on a letter-initial extension is what excludes them.
  local -a negatives=(
    '17:46:53.763  INFO  logging'
    'JetBrains Toolbox 3.10.0.90010 at 2026-12-06'
    'tmux 3.6a'
    'took 1.5:30 somehow'
  )
  local n
  for n in "${negatives[@]}"; do
    run bash -c "printf '%s\n' \"\$1\" | rg --quiet $(printf '%q ' "${rules[@]}")" _ "$n"
    [ "$status" -ne 0 ] || { echo "matched something in: $n"; return 1; }
  done
}

@test "wezterm: file:line clicks route to an installed JetBrains launcher" {
  command -v luajit >/dev/null || skip "luajit not installed"

  cat > "$BATS_TEST_TMPDIR/route.lua" <<'LUA'
package.preload["wezterm"] = function()
  return {
    default_hyperlink_rules = function() return {} end,
    font_with_fallback = function(t) return t end,
    font = function(t) return t end,
    on = function(name, fn) _G.HANDLERS = _G.HANDLERS or {}; _G.HANDLERS[name] = fn end,
    -- No tmux in the harness, so base_dir() falls through to the pane.
    run_child_process = function() return false, "", "" end,
    background_child_process = function(argv) _G.SPAWNED = argv end,
    log_info = function() end,
    log_warn = function() end,
    log_error = function() end,
    -- Every action name resolves to itself, which is enough for a config that
    -- only stores them in a table for WezTerm to interpret later.
    action = setmetatable({}, { __index = function(_, k) return k end }),
  }
end
dofile(os.getenv("WEZTERM_CFG"))

local window = { toast_notification = function(_, _, body) _G.TOAST = body end }
local pane = { get_current_working_dir = function() return os.getenv("BASE_DIR") end }

local function click(uri)
  _G.SPAWNED, _G.TOAST = nil, nil
  _G.HANDLERS["open-uri"](window, pane, uri)
end

-- An absolute path to a file that exists: must spawn with --line.
click("file-line://" .. os.getenv("WEZTERM_CFG") .. ":9")
assert(_G.SPAWNED, "no launcher spawned for an absolute path: " .. tostring(_G.TOAST))
assert(_G.SPAWNED[2] == "--line" and _G.SPAWNED[3] == "9",
  "expected --line 9, got " .. table.concat(_G.SPAWNED, " ", 2, 3))
assert(_G.SPAWNED[4] == os.getenv("WEZTERM_CFG"), "wrong file: " .. _G.SPAWNED[4])
io.write("launcher=", _G.SPAWNED[1], "\n")

-- A relative path resolved against the pane's cwd, with a column suffix.
click("file-line://test/run.sh:135:4")
assert(_G.SPAWNED, "no launcher spawned for a relative path: " .. tostring(_G.TOAST))
assert(_G.SPAWNED[3] == "135", "column suffix not stripped from the line: " .. _G.SPAWNED[3])
assert(_G.SPAWNED[4] == os.getenv("BASE_DIR") .. "/test/run.sh", "wrong file: " .. _G.SPAWNED[4])

-- A path that does not exist must report itself, not spawn an IDE on nothing.
click("file-line://no/such/file.rs:1")
assert(not _G.SPAWNED, "spawned an IDE for a nonexistent file")
assert(_G.TOAST and _G.TOAST:find("No such file"), "no toast for a missing file")

-- An http URI is not ours: the handler must leave it for WezTerm.
click("https://example.com/x")
assert(not _G.SPAWNED and not _G.TOAST, "handler claimed a non-file-line URI")
LUA

  [ -d "$HOME/.local/share/JetBrains/Toolbox/scripts" ] \
    || [ -d "$HOME/Library/Application Support/JetBrains/Toolbox/scripts" ] \
    || skip "JetBrains Toolbox not installed on this machine"

  WEZTERM_CFG="$WEZTERM_CFG" BASE_DIR="$REPO_ROOT" run luajit "$BATS_TEST_TMPDIR/route.lua"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Toolbox/scripts/"* ]]
}

@test "wezterm: Homebrew paths are in the configured PATH (GUI launch finds tmux)" {
  # This is the one grep worth keeping — catches the actual bug fix where
  # macOS GUI launches of WezTerm.app inherit a minimal PATH missing brew.
  grep -qF 'PATH = "/opt/homebrew/bin:/usr/local/bin:' "$WEZTERM_CFG"
}
