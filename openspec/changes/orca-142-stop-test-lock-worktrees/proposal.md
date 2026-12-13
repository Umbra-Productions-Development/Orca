## Why

Since #115 (PR #140), the test-lock block sends a session in worktree A to run `orca-lc test-lock on` in worktree B, the one that holds the file. The Stop hook (`hooks/stop.sh`) checks `orca-lc test-lock status` only in the session's cwd. So a lock this session left on in B is never flagged at stop. Before #115, the workaround was to unlock the session's own checkout, which Stop did catch (issue #142, Risks of `openspec/changes/orca-115-test-lock-file-repo/design.md`).

## What Changes

- `orca-lc test-lock on` writes the unlocking session's id, `CLAUDE_CODE_SESSION_ID`, into the marker `<gitdir>/orca-allow-test-edits`. With the variable unset, the marker stays empty, as today. `off`, `status` and the pretool check, which only tests whether the marker exists, are unchanged.
- `hooks/stop.sh` still flags a lock in the session's own worktree, whoever set it. It also walks `git worktree list --porcelain` and flags each other worktree whose marker holds the Stop payload's `session_id`, naming it by its directory basename: `test-lock still on in ORCA-87`.
- README's Test lock line and `docs/daily-use.md` say the Stop hook flags a lock you left on in another worktree.
- New cases in `tests/hook-stop.test.sh` and `tests/test-lock.test.sh`.

## Impact

- Code: `bin/orca-lc` (`cmd_test_lock`), `hooks/stop.sh`. Docs: `README.md`, `docs/daily-use.md`. Tests: `tests/hook-stop.test.sh`, `tests/test-lock.test.sh`.
- Behaviour: a session's Stop message now lists the other worktrees it unlocked and did not lock again. Locks set by other sessions in other worktrees are never listed.
- A stopgap: #306 (v0.4) replaces the per-worktree lock with a per-file allow checked at commit time, and this change with it.
- Out of scope: SubagentStop (apply and review subagents run in the orchestrator's session, so their locks carry its id and show at its Stop); a `test-lock` subcommand that lists locks.
