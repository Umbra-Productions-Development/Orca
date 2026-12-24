## 1. Test first

- [x] 1.1 `tests/discover.test.sh`: add the padding-`wc` case from design.md "Test" (`orca-lc test-lock on`, reason in commit body, `orca-lc test-lock off`).
- [x] 1.2 Confirm it fails on the current code (via `orca-lc test-affected`, never a direct `bash tests/...`).

## 2. Fix

- [x] 2.1 `bin/orca-lc` `cmd_context`: `u=$(( $(cmd_triage | wc -l) ))`.
- [x] 2.2 Confirm the case passes (`orca-lc test-affected`).
- [x] 2.3 Run `orca-lc gate`; it passes. PR notes: "Verified on Linux (stubbed BSD wc)"; leave "Verified on macOS" open.
