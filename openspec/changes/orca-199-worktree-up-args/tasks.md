## 1. bin/orca-lc

- [x] 1.1 `cmd_worktree` `up`: replace the `$1`/`$2` reads and the `--stack` scan with the loop in design.md "Parsing"; keep the rest of `up` unchanged.
- [x] 1.2 `cmd_worktree` `down`: same loop with `--force`; keep the rest of `down` unchanged.
- [x] 1.3 `up` and `down`: every bare word takes the next slot, empty or not (a counter, not an emptiness test), so `up "" feat/x` fails `missing <ticket>` (review suggestion).

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 2.1 `tests/worktree.test.sh`: add cases 1–5 in design.md "Tests".
- [x] 2.2 Confirm case 1 fails before 1.1 and passes after it.
- [x] 2.4 `tests/worktree.test.sh`: `worktree down` refuses an extra bare word; `worktree up "" feat/x` fails with `missing` and creates nothing (review suggestions; cases 6–7 in design.md "Tests").
- [x] 2.5 `tests/worktree.test.sh`: `worktree up --stack A-5 feat/c` lands on `feat/c` with the stack up (review suggestion; case 8 in design.md "Tests").
- [x] 2.3 Run `orca-lc gate`; it passes on Linux.
