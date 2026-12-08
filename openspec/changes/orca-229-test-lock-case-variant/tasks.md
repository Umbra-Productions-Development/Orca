## 1. hooks/pretool.sh

- [x] 1.1 In `test_lock`, before the `testGlob` match, set the case flag per design.md "The match": `-i` when `m` exists and its `tr a-zA-Z A-Za-z` spelling is `-ef` the same file (trailing-newline sentinel kept), else none. Match with `grep -q${ci}E`. Add a one-line comment saying why.

## 2. Docs

- [ ] 2.1 `README.md` `testGlob` row: on a case-insensitive filesystem the regex is matched ignoring case, so a case-variant name of an existing test is guarded.

## 3. Tests

- [ ] 3.1 `tests/pretool-edit-lock.test.sh`: add the cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [ ] 3.2 Run `orca-lc test-affected`, then `orca-lc gate`; all pass. Note in the PR that the case-insensitive cases skipped on Linux and the macOS box is open.
