## 1. bin/orca-lc

- [ ] 1.1 `cmd_worktree` `up`: replace the `$1`/`$2` reads and the `--stack` scan with the loop in design.md "Parsing"; keep the rest of `up` unchanged.
- [ ] 1.2 `cmd_worktree` `down`: same loop with `--force`; keep the rest of `down` unchanged.

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [ ] 2.1 `tests/worktree.test.sh`: add the five cases in design.md "Tests".
- [ ] 2.2 Confirm case 1 fails before 1.1 and passes after it.
- [ ] 2.3 Run `orca-lc gate`; it passes on Linux.
