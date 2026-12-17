## 1. Temp safety

- [ ] 1.1 `orca-lc test-lock on`. In `tests/workflows.test.sh`, insert the guard line as in design.md "The guard line", and replace `d=$(mktemp -d)` (`:202`) with `temp_dir d` as in "The temp dir". Change nothing else. Commit with the reason in the body: the file fails `tests/temp-safety.test.sh` case 7 (#358), so the test itself is wrong. `orca-lc test-lock off`.
- [ ] 1.2 Through the runner, `tests/temp-safety.test.sh` and `tests/workflows.test.sh` both pass (`orca-lc test-affected`, or `tests/run.sh` naming both files). Then `orca-lc gate` passes.
