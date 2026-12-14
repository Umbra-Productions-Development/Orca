## 1. Test

- [x] 1.1 `orca-lc test-lock on`; add case 15 to `tests/base.test.sh` as in design.md "Test"; `orca-lc test-lock off`. The commit body gives the reason for the test edit and states the case passes on main because #149 fixed #88.
- [x] 1.2 Confirm case 15 would catch the bug: with `cmd_evidence` temporarily diffing against local `main` instead of `$mb` (not committed), the case fails; say so in the commit body.

## 2. Gate

- [x] 2.1 Run `orca-lc gate`, the project gate in `.orca/config.json` (`bash -n`, shellcheck, `tests/run.sh`, gitleaks), and record its result on this line: the closing `ORCA_GATE_*` line and the `tests/run.sh` count. Excalimbito's checkout has no `.orca/config.json`, so `orca-lc gate` cannot run there; in the PR #329 review (comment 4917075966) they ran `tests/run.sh` instead: 30/30 passed. Result here (2026-12-14, gate run on the branch's tree before this result line was added): `ORCA_GATE_PASS`; `tests/run.sh`: 30/30 test files passed.
