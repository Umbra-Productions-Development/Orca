## 1. Tests first

- [x] 1.1 `tests/leak-check.test.sh`: cases 1–3 in design.md "Tests" (forced `color.ui`, forced `color.diff`, textconv) (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 `tests/base.test.sh`: case 4 (evidence under forced color holds no escape byte).
- [ ] 1.3 `tests/gate-fresh.test.sh`: case 5 (forced color does not change the gate signature).
- [ ] 1.4 Confirm cases 1–5 fail on the unchanged code; commit the tests and say so in the commit body.

## 2. Code

- [ ] 2.1 `bin/orca-lc` `leak_commits`: add `--no-color --no-ext-diff --no-textconv` to the `git show -p` call (design.md "leak_commits").
- [ ] 2.2 `cmd_evidence`: `git diff --no-color --stat "$mb"`.
- [ ] 2.3 `tree_sig`: `git diff --no-color HEAD`.
- [ ] 2.4 Confirm cases 1–5 pass; say so in the commit body.

## 3. Gate

- [ ] 3.1 Run `orca-lc gate`; it passes.
