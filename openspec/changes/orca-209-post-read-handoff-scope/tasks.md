## 1. bin/orca-lc

- [x] 1.1 `cmd_handoff consume`: after the existence check, refuse (`die`, exit 1, nothing moved) unless the file's physical directory's parent is the physical `$(shared)/handoffs` and `fm role "$f"` is non-empty (design.md "Change").
- [x] 1.2 `cmd_handoff`: only `write` and `list` create `<sharedDir>/handoffs`, so `consume` creates no `.orca` in a repo that is not an Orca repo (design.md "Change").
- [x] 1.3 `cmd_tidy`: run each consume in a subshell and keep going when one is refused, so a refused file leaves the rest archived (design.md "Change").
- [x] 1.4 `cmd_handoff consume`: the refusal names the condition that failed (not directly in `<sharedDir>/handoffs/<ticket>/`, or no `role:` front matter) (design.md "Change").

## 2. hooks/post-read.sh

- [x] 2.1 Run consume from the session `cwd` first, then from the read file's directory when that is refused, and make the comment above the loop say so; output and writer skip unchanged (design.md "Change"; the archive skip goes in 2.2).
- [x] 2.2 Drop the `*/handoffs/*/archive/*` skip: consume refuses archive/ paths, and the hook's output for them stays empty (design.md "Change").

## 3. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 3.1 `tests/handoff.test.sh`: the consume cases in design.md "Tests".
- [x] 3.2 `tests/hook-post-read.test.sh`: the hook cases in design.md "Tests".
- [x] 3.3 Run the affected tests (`orca-lc test-affected`) and the gate (`orca-lc gate`); all pass on Linux.
- [x] 3.4 `tests/handoff.test.sh`: tidy past a refused file still archives the other consumed handoffs.
- [x] 3.5 `tests/hook-post-read.test.sh`: a handoff under a sharedDir outside any repo is consumed from the session `cwd`, and left in place when that `cwd` is not its repo.
- [x] 3.6 `tests/hook-post-read.test.sh`: a reader session in a linked worktree, `sharedDir` at the main checkout's `.orca`, reads a handoff; it is consumed and `consumed-by:` carries the reader's id (design.md "Tests").
- [x] 3.7 `tests/hook-post-read.test.sh`: every temp dir comes from `temp_dir` in `tests/lib.sh`, no bare `$(mktemp` (the #350 rule, `tests/temp-safety.test.sh` case 7).
- [x] 3.8 Rerun the affected tests and the gate after 2.1, 3.6 and 3.7; all pass on Linux.

## 4. Rebase onto main after #341 (ORCA-70: identity keyed by session id)

- [x] 4.1 Resolve the rebase conflicts keeping both sides: `hooks/post-read.sh` exports `CLAUDE_SESSION_ID` from the payload before this change's consume loop, and `cmd_tidy` keeps ORCA-70's code with each consume in a refusal-tolerant subshell (1.3).
- [x] 4.2 `tests/hook-post-read.test.sh`: the linked-worktree reader cases (3.6) read as the session that ran `name --set` there (`reader-wt`), since identity is now found by the payload's session id, not the pane.
- [ ] 4.3 Rerun the affected tests and the gate after 4.2; all pass on Linux.
