## 1. Tests first

- [x] 1.1 `tests/leak-check.test.sh`: cases 1–3 in design.md "Tests" (forced `color.ui`, forced `color.diff`, textconv) (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 `tests/base.test.sh`: case 4 (evidence under forced color holds no escape byte).
- [x] 1.3 `tests/gate-fresh.test.sh`: case 5 (forced color does not change the gate signature).
- [x] 1.4 Confirm cases 1–5 fail on the unchanged code; commit the tests and say so in the commit body.

## 2. Code

- [x] 2.1 `bin/orca-lc` `leak_commits`: add `--no-color --no-ext-diff --no-textconv` to the `git show -p` call (design.md "leak_commits").
- [x] 2.2 `cmd_evidence`: `git diff --no-color --stat "$mb"`.
- [x] 2.3 `tree_sig`: `git diff --no-color HEAD`.
- [x] 2.4 Confirm cases 1–5 pass; say so in the commit body.

## 3. Gate

- [x] 3.1 Run `orca-lc gate`; it passes.

## 4. Review fixes

- [x] 4.1 `tests/base.test.sh` case 4: scope the "still lists mine.txt" assert to the evidence file's "## Changed files" section, so the codegraph stub's "Affected test files" listing cannot satisfy it (review suggestion on PR #286, chosen by the user).
- [x] 4.2 `tests/leak-check.test.sh`: drop the `gc()` helper and run the forced-color and textconv cases through `lc` with the `GIT_CONFIG_COUNT/KEY_0/VALUE_0` prefix on the call; confirm they still fail without the `leak_commits` flags and pass with them (review suggestion on PR #286).
- [x] 4.3 `tests/gate-fresh.test.sh`: case 6 in design.md "Tests" (`diff.external=true` does not hide a tracked edit from `gate-fresh`) (`orca-lc test-lock on`, reason in commit body, `test-lock off`); confirm it fails on the current `tree_sig` and commit it saying so (review suggestion on PR #286, chosen by the user).
- [x] 4.4 `bin/orca-lc` `tree_sig`: `git diff --no-color --no-ext-diff HEAD` (design.md "tree_sig"); confirm case 6 and cases 1–5 pass; say so in the commit body.
- [x] 4.5 Run `orca-lc gate`; it passes.

## 5. Textconv in tree_sig

- [x] 5.1 `tests/gate-fresh.test.sh`: case 7 in design.md "Tests" (a textconv driver mapping old and new contents to the same text does not hide a tracked edit from `gate-fresh`) (`orca-lc test-lock on`, reason in commit body, `test-lock off`); confirm it fails on the current `tree_sig` and commit it saying so (local review suggestion on PR #286, chosen by the user).
- [x] 5.2 `bin/orca-lc` `tree_sig`: `git diff --no-color --no-ext-diff --no-textconv HEAD` (design.md "tree_sig"); confirm case 7 and cases 1–6 pass; say so in the commit body.
- [ ] 5.3 Run `orca-lc gate`; it passes.
