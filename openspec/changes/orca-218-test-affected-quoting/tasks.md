## 1. Tests

- [x] 1.1 New `tests/test-affected.test.sh` with the two cases in design.md "Tests" (`orca-lc test-lock on`, reason in commit body, `test-lock off`); confirm both fail on current main and say so in the commit body.

## 2. test-affected

- [x] 2.1 `bin/orca-lc` `cmd_test_affected`: read the affected files into an array (bash 3.2-safe loop) and run `bash -c "$tc \"\$@\"" _ "${list[@]}"` (design.md "test-affected").
- [x] 2.2 Confirm both cases pass; run `orca-lc gate`; it passes.

## 3. Raw names from git (PR #293 review)

- [x] 3.1 `tests/test-affected.test.sh`: add case 3 from design.md "Tests" (names with `"` and `\`; `orca-lc test-lock on`, reason in commit body, `test-lock off`); confirm it fails on the current branch and say so in the commit body.
- [x] 3.2 `bin/orca-lc` `cmd_test_affected`: read the names with `git diff --name-only -z` and `git ls-files -z --others --exclude-standard`, then `tr '\0' '\n' | sort -u | codegraph affected --stdin --quiet` (design.md "test-affected").
- [x] 3.3 Check by hand against the installed `codegraph` (not the stub) that a name with `"` and one with `\` go through `codegraph affected --stdin` unchanged. Result (`codegraph` 1.6.2): the `"` name passes unchanged; `\` becomes `/` on stdin and as an argument, and a `\` test file reached through its source file is not listed. Reported to the orchestrator; the user kept `-z` and scoped `\` out (design.md "Decisions").
- [ ] 3.4 `tests/test-affected.test.sh`: narrow case 3 to the `"` name, per design.md "Tests": drop the `back\slash.test.sh` fixture and its `ARG:` assert (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [ ] 3.5 After 3.4, confirm all three cases pass; run `orca-lc gate`; it passes.
