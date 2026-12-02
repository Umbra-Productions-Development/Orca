## 1. Tests

- [ ] 1.1 New `tests/test-affected.test.sh` with the two cases in design.md "Tests" (`orca-lc test-lock on`, reason in commit body, `test-lock off`); confirm both fail on current main and say so in the commit body.

## 2. test-affected

- [ ] 2.1 `bin/orca-lc` `cmd_test_affected`: read the affected files into an array (bash 3.2-safe loop) and run `bash -c "$tc \"\$@\"" _ "${list[@]}"` (design.md "test-affected").
- [ ] 2.2 Confirm both cases pass; run `orca-lc gate`; it passes.
