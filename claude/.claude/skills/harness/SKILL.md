---
name: harness
description: Use when work on a repo will outlast one session — a long build, a migration, a backlog worked one piece at a time — or when the user asks about long-running agents, session handoff, a feature list or worklist, a progress log, or leaving Claude running unattended in a loop. Covers scaffolding the harness once and the protocol every later session follows.
---

# harness

A new session knows nothing about the last one. A harness is the small set of
files in the repo that carries state across that gap: what is left to do, what
already happened, and one command that proves the repo still works.

Three jobs. Only the first is once per repo.

## 1. Set up (once)

Look before writing anything. A repo usually already has some of this — a test
suite, a dev-server target, an issue tracker. Use what is there; the harness is
the missing continuity, not a second copy of the build.

Then create, in the target repo:

| File | Holds |
| --- | --- |
| `.agent/worklist.json` | every outstanding item, each `"passing": false`. Schema and how to decompose: `worklist.md` |
| `.agent/progress.md` | append-only log, one entry per session. Format below |
| `.agent/init.sh` | **only if** no single command already starts and smoke-tests the repo. If one exists, name it in `worklist.json`'s `verify` field and leave it alone |

Seed `progress.md` with one entry: the goal, the state the repo was found in,
and the verify command. Add `.agent/logs/` to `.gitignore`. Commit the scaffold
on its own (`chore: add agent harness`) so the baseline is a visible point in
the history.

Last, add a short pointer in that repo's own `CLAUDE.md` — the harness is
useless if a session does not know to read it. Name the three files and the
verify command; that is all a session needs to find its way in.

`.agent/` is committed, not ignored. It is that repo's own content, written
once by hand for that repo — not a generated copy of anything in ai-tools, and
not covered by the rule against writing derived files into another repo.

## 2. Every session

Follow this in order. Steps 1–3 are cheap and catch a broken handoff before any
work is wasted on top of it.

1. `pwd`, `git status`, `git log --oneline -10`. Confirm where you are and that
   the tree is clean.
2. `tail -40 .agent/progress.md`, then read `.agent/worklist.json`.
3. **Run the verify command before editing anything.** It proves the repo was
   not left broken. If it fails, repairing that *is* this session's work — say
   so and do nothing else.
4. Pick **exactly one** item: the highest-priority item with `"passing": false`.
   One item per session. Do not start a second because the first went quickly;
   stop and hand off instead.
5. Implement it. Then verify it end to end, the way a user would — drive the
   real interface, do not conclude it works by reading the code. For a web UI
   that means a browser MCP server; `runner.md` has the config and its traps.
6. Flip `"passing": true` only on an end-to-end check you actually ran.
7. End the session with a commit **and** a new `progress.md` entry. Both, every
   time.

```markdown
## 2026-12-04 — auth-login-form
- **Did:** added the POST /session handler and the login form.
- **Tested:** logged in as a seeded user in Chrome, landed on /dashboard.
- **Next:** logout is still unimplemented; `auth-logout` is the next item.
- **Left behind:** the form posts in plain text over http in dev only.
```

Newest entry at the end of the file.

## 3. Unattended

Running the loop with no human in it needs a runner script, a stored prompt,
and stop conditions that fire before it can thrash. All three are in
`runner.md`. Read it before setting one up — the stop conditions are the point,
and an unattended agent commits without review, so it belongs on a branch or a
throwaway worktree.

## Why each file exists

Each one answers a specific failure, from Anthropic's *Effective harnesses for
long-running agents*. Deleting one brings its failure straight back.

| Failure | Answered by |
| --- | --- |
| Declares victory while features are missing | the worklist, with everything `false` until verified |
| Burns the session working out how to run the project | one verify command, named in the worklist |
| Marks an item done that was never exercised | `steps` on every item, run end to end |
| Hands off silently or hands off a broken tree | the progress entry and the commit, every session |

## Rules

1. **Never edit or delete a worklist item to make progress look better.** An
   item that turns out to be wrong gets a new item and a progress note saying
   why — never a quiet rewrite. This is the one rule the whole harness rests on.
2. **`"passing": true` means verified end to end.** Not implemented, not
   compiling, not reviewed.
3. **One item per session.** The failure mode being prevented is an agent
   trying to one-shot the whole thing and leaving half of it broken.
4. **Never finish without the commit and the progress entry.** An uncommitted
   session is worse than no session: the next one starts on a dirty tree it
   cannot explain.
5. **Keep the worklist to outstanding work.** In an existing repo, things that
   already work are not items. Only a greenfield build starts with everything
   in the list.
