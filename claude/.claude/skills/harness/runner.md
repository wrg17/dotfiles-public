# Running it unattended

The loop is one `claude -p` per worklist item, in a shell `for`. The hard part
is not the loop — it is stopping. An agent with no human in it will happily
spend twenty sessions failing at the same item, or keep going on a tree it has
broken.

An unattended agent commits without review. **Run it on a branch, or in a
`git worktree`, never on the default branch.**

## The runner

Writes to `.agent/run.sh` in the target repo. Shellcheck-clean, resolves its own
root, and refuses to start rather than guessing.

```bash
#!/usr/bin/env bash
set -euo pipefail

root="$(git rev-parse --show-toplevel)"
cd "$root"

max="${1:-10}"
worklist=".agent/worklist.json"
log_dir=".agent/logs"
mkdir -p "$log_dir"

for ((i = 1; i <= max; i++)); do
  remaining="$(jq -r '[.items[] | select(.passing == false)] | length' "$worklist")"
  if [[ "$remaining" -eq 0 ]]; then
    printf 'worklist exhausted after %d session(s)\n' "$((i - 1))"
    exit 0
  fi

  if ! git diff --quiet || ! git diff --cached --quiet; then
    printf 'session %d: tree is dirty, refusing to start\n' "$i" >&2
    exit 1
  fi

  before="$(git rev-parse HEAD)"
  printf '=== session %d/%d, %s item(s) left ===\n' "$i" "$max" "$remaining"

  claude -p "$(cat .agent/coding-prompt.md)" \
    --permission-mode acceptEdits \
    >"$log_dir/session-$i.log" 2>&1 || true

  if [[ "$(git rev-parse HEAD)" == "$before" ]]; then
    printf 'session %d produced no commit; stopping. see %s/session-%d.log\n' \
      "$i" "$log_dir" "$i" >&2
    exit 1
  fi
done

printf 'hit the %d-session cap with %s item(s) left\n' \
  "$max" "$(jq -r '[.items[] | select(.passing == false)] | length' "$worklist")"
```

### The stop conditions, and why each one

| Stops when | Because |
| --- | --- |
| no `passing: false` items left | the work is done; nothing to invent |
| the tree is dirty at the top of a session | the previous session left a mess; stacking on it buries the cause |
| a session produced no new commit | the agent is stuck or looping. No commit is the cheapest stall signal there is, and it needs no model to read it |
| `max` sessions reached | a hard ceiling on spend, defaulted low. Raise it deliberately, per run |

`|| true` on the `claude` call is intentional: a non-zero exit is not the signal
worth acting on. The commit check is, and it runs either way.

## Browser verification

Step 5 of the session protocol says to drive the real interface. For anything
with a web UI that means a browser MCP server, declared in the target repo's
`.mcp.json` so it is version-controlled beside the code it tests:

```json
{
  "mcpServers": {
    "playwright": {
      "type": "stdio",
      "command": "npx",
      "args": ["-y", "@playwright/mcp@0.0.86", "--headless", "--browser", "chromium"]
    }
  }
}
```

Three things that are easy to get wrong:

- **The article's Puppeteer MCP is archived.** `@modelcontextprotocol/server-puppeteer`
  is published deprecated — "Archived and unmaintained; no security guarantees".
  Use `@playwright/mcp`; `chrome-devtools-mcp` is the other maintained option.
- **`--browser chromium` is not optional.** The server defaults to the *system
  Chrome channel* and dies with `Chromium distribution 'chrome' is not found at
  /opt/google/chrome/chrome` if Chrome is not installed. The flag points it at
  Playwright's own Chromium in `~/.cache/ms-playwright` instead. Install that
  once with `npx playwright install chromium`.
- **Pin the version.** `@latest` in a config an unattended loop runs is a silent
  change of behaviour mid-run.

MCP servers **cannot** be declared in `settings.json` — only `.mcp.json`
(project) or `~/.claude.json` (user scope, which holds credentials and session
state and so is usually not version-controlled).
Prefer project scope when the repo is shared — it is tracked, and travels with
the code it tests. If `claude mcp list` already shows a `playwright` server at
user scope, it works everywhere and a per-repo `.mcp.json` is redundant; do not
add a second one.

## Permissions

`--permission-mode acceptEdits` lets it write files and still stops at commands
that need approval — which an unattended run will then hang on. Decide up front:

- **Preferred:** `acceptEdits` plus a `permissions.allow` list in the repo's
  `.claude/settings.json` naming the exact commands the loop needs (its test
  runner, `git commit`, its dev server). Everything else stops the run, which is
  the correct outcome.
- **Last resort:** `--dangerously-skip-permissions`, and only in a throwaway
  worktree or container you are willing to lose.

## The prompt

`.agent/coding-prompt.md`, read fresh each session. Mirror the session protocol
in `SKILL.md`, concretely, and keep it short — it is the whole of what the
session knows.

```markdown
You are one session in a long-running effort. You have no memory of previous
sessions; everything you need is in the repo.

1. Run `pwd`, `git status`, `git log --oneline -10`.
2. Read the last 40 lines of `.agent/progress.md`, then `.agent/worklist.json`.
3. Run the `verify` command from the worklist before changing anything. If it
   fails, repairing it is this session's entire job — do that, commit, log, stop.
4. Take the single highest-priority item with `"passing": false`. Only that one.
5. Implement it, then run its `steps` end to end against the running app. Do not
   conclude it works by reading the code.
6. Set `"passing": true` only if those steps passed. Never edit or delete an
   item for any other reason; if an item is wrong, add a new one and say why in
   the progress log.
7. Commit with a message naming the item id, append a progress entry (Did /
   Tested / Next / Left behind), and stop. Do not start a second item.
```

The initializer is a separate, one-off prompt — but setting a harness up is a
judgement call about an existing repo, so do it interactively with the "Set up"
section of `SKILL.md` rather than scripting it.

## Watching a run

```sh
tail -f .agent/logs/session-*.log         # the live session
git log --oneline                          # one commit per completed item
jq -r '[.items[] | select(.passing)] | length' .agent/worklist.json
```

If a run stops on the no-commit condition, read that session's log before
restarting. Restarting without reading it is how twenty sessions get spent on
one item.
