# Design: the Stop hook flags a test lock left on in another worktree

## Context

Established facts (main at b407e0e):

- `cmd_test_lock` in `bin/orca-lc`: `on` touches `$(gitdir)/orca-allow-test-edits`, `off` removes it, `status` prints `unlocked` when the file exists. The file is empty. A linked worktree's git dir is `.git/worktrees/<name>`, so each worktree has its own lock.
- `hooks/pretool.sh` `test_lock` checks only that the marker exists, in the git dir of the worktree that holds the edited file (#115). Its content is never read.
- `hooks/stop.sh` runs from the payload `cwd`, exits outside an Orca repo, and adds `test-lock still on` when `orca-lc test-lock status` in that cwd prints `unlocked`. Its output is one `{systemMessage}` for the user, never for Claude.
- Claude Code exports `CLAUDE_CODE_SESSION_ID` to the Bash tool's environment. It equals the `session_id` in hook payloads, checked in this ticket's propose session. The identity file (`orca-lc name`) cannot stand in: it lives in the session's own git dir, keyed by pane, so `orca-lc` run in another worktree does not find it.
- `tests/lib.sh` `payload` sets `session_id: "test-session"`.

## Marker

`test-lock on` writes `${CLAUDE_CODE_SESSION_ID:-}` followed by a newline to the marker, replacing what was there. A later `on` from another session takes the lock over. With the variable unset or empty, the marker is written empty, as today. `on`'s output, `off` and `status` do not change.

## Stop hook

After the existing cwd check, which stays as it is and flags the own worktree's lock whatever it holds:

1. `sid` is the payload's `session_id`. Empty: skip the scan.
2. `own=$(git rev-parse --absolute-git-dir)`.
3. For each `worktree <path>` line of `git worktree list --porcelain`, the whole rest of the line being the path: skip when the directory is missing. `gd=$(git -C "$path" rev-parse --absolute-git-dir)`; skip when it fails or equals `own`.
4. When `$gd/orca-allow-test-edits` exists and its first line equals `sid`, add `test-lock still on in $(basename "$path")`.

The main checkout is listed like any other worktree and is named by its directory, such as `Orca`. Only the basename is printed, never the full path.

## Tests

All are test edits: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`. Each case sets or unsets `CLAUDE_CODE_SESSION_ID` itself, because the runner may inherit the variable from a live session.

`tests/test-lock.test.sh`:

- `CLAUDE_CODE_SESSION_ID=s1 orca-lc test-lock on`: the marker's first line is `s1`, and `status` prints `unlocked`.
- With the variable unset, `on` leaves an empty marker and `status` prints `unlocked`.

`tests/hook-stop.test.sh`, a repo with a linked worktree `W`, the session in the main checkout with a fresh gate and a clean tree:

- `W` unlocked with `CLAUDE_CODE_SESSION_ID=test-session`: the message contains `test-lock still on in <basename of W>`.
- `W` unlocked with another id: nothing printed.
- `W` unlocked with the variable unset (empty marker): nothing printed.
- The own worktree unlocked with another id: `test-lock still on` is still named, as today.
- After `test-lock off` in `W`: nothing printed.

## Decisions

- The Stop hook checks the session's own worktree, as today, plus any other worktree of the repo whose lock holds this session's id. A lock another session set in another worktree is never flagged: with many tickets in parallel, flagging every lock would make the line noise — user (recommended, accepted in grilling, Q1).
- The marker carries `CLAUDE_CODE_SESSION_ID`, and nothing else. With it unset, the marker stays empty and only the cwd check applies. No fallback to `HERDR_PANE_ID`: a pane outlives its session after `role start --new`, so a pane match would flag an earlier job's lock. The identity file is not reachable from another worktree — user (recommended, accepted in grilling, Q4).
- The message names each other worktree by its directory basename, `test-lock still on in <name>`, and never a full path. The own-worktree case keeps `test-lock still on` — user (recommended, accepted in grilling, Q2).
- The scan lives inline in `hooks/stop.sh`, with no new `test-lock` subcommand: Stop is the only caller, and #306 replaces the lock a release later — user (recommended, accepted in grilling, Q5).
- Done now as a v0.3 stopgap rather than folded into #306 (v0.4) — user (recommended, accepted in grilling, Q3).
- Tests go in the existing `tests/hook-stop.test.sh` and `tests/test-lock.test.sh` — user (confirmed with the decision list).
- `.openspec.yaml` uses `skip_specs: true`, as the sibling change `orca-115-test-lock-file-repo` does — user (confirmed with the decision list).

## Overlaps

- #324 (ORCA-229) and #291 (ORCA-141) change `test_lock` in `hooks/pretool.sh`. This change leaves that file alone and the marker's existence still decides the lock, so they don't interact.
- #295 (ORCA-138) changes `cmd_worktree` in `bin/orca-lc`, away from `cmd_test_lock`. Its "locked worktree" is `git worktree lock`, unrelated.
- #306 (v0.4) replaces the per-worktree lock and this change with it.

## Risks

- `CLAUDE_CODE_SESSION_ID` is not a documented Claude Code variable. If it disappears, markers are written empty and the Stop hook falls back to today's cwd-only check. Nothing breaks.
- A lock this session set in another worktree and another session then took over with its own `on` is that session's to flag, not this one's.
- A lock set from outside Claude Code (a plain terminal) carries no id and is flagged only from its own worktree, as today.
- `git worktree list` is read on every Stop. It is local and fast, but the scan grows with the number of worktrees.
