## 1. Test

- [x] 1.1 `orca-lc test-lock on`; add case 15 to `tests/base.test.sh` as in design.md "Test"; `orca-lc test-lock off`. The commit body gives the reason for the test edit and states the case passes on main because #149 fixed #88.
- [ ] 1.2 Confirm case 15 would catch the bug: with `cmd_evidence` temporarily diffing against local `main` instead of `$mb` (not committed), the case fails; say so in the commit body.

## 2. Gate

- [ ] 2.1 Run `orca-lc gate`; it passes.
