## 1. Tests first

- [x] 1.1 New `tests/run.test.sh` with cases 1–7 in design.md "Tests" (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [ ] 1.2 Confirm cases 1, 2, 4, 5 and 6 fail on main's run.sh; say so in the commit body.

## 2. run.sh

- [ ] 2.1 Read and check `ORCA_TEST_TIMEOUT` (default 600, `0` none, else exit 2); look up `timeout`/`gtimeout` once and print the no-limit notice when a limit is set and neither exists (design.md "Running one file").
- [ ] 2.2 Run each file with `</dev/null`, under `timeout --kill-after=10s <limit>s` when available, in the background with an INT/TERM trap forwarding TERM to it, then wait.
- [ ] 2.3 Name a timed-out file: `FAIL: <basename> timed out after <N>s` on 124/137 at or past the limit; other failures keep the generic line.
- [ ] 2.4 Print `  took <N>s` after each file that ran and ` in <N>s` on the summary line (design.md "Output").
- [ ] 2.5 Update run.sh's header comment for stdin, the limit and `ORCA_TEST_TIMEOUT`.

## 3. Docs and checks

- [ ] 3.1 `README.md` Contributing: each file gets stdin from `/dev/null` and a 600 s limit, `ORCA_TEST_TIMEOUT` to change it (`0` for none).
- [ ] 3.2 By hand, from a terminal: `ORCA_TEST_TIMEOUT=60 bash tests/run.sh` on a fixture that sleeps, press Ctrl-C; run.sh and the sleep both end and no temp dir is left. Say so in the commit body.
- [ ] 3.3 Run `orca-lc gate`; it passes.
