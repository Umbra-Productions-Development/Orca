## 1. Marker

- [x] 1.1 `bin/orca-lc` `cmd_test_lock`: `on` writes `${CLAUDE_CODE_SESSION_ID:-}` and a newline to the marker instead of `touch` (design.md "Marker"). `off`, `status` and the messages are unchanged.

## 2. Stop hook

- [x] 2.1 `hooks/stop.sh`: after the cwd check, scan the other worktrees for a marker holding the payload's `session_id` and add `test-lock still on in <basename>` for each (design.md "Stop hook"). Update the header comment if it no longer says what the hook checks.

## 3. Docs

- [x] 3.1 `README.md` Test lock line and `docs/daily-use.md` test-lock line: the Stop hook also flags a lock you left on in another worktree.

## 4. Tests

- [x] 4.1 `orca-lc test-lock on`. Add the cases in design.md "Tests" to `tests/test-lock.test.sh` and `tests/hook-stop.test.sh`, and confirm the new Stop cases fail on the current code. Then `orca-lc test-lock off`. The commit body gives the reason.
- [x] 4.2 Run `orca-lc test-affected`, then `orca-lc gate`; all pass.
- [ ] 4.3 Verify on native Linux: a session in one worktree runs `orca-lc test-lock on` in another and stops: the Stop line names that worktree. After `test-lock off` there, it does not.
