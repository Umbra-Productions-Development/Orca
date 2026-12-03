## 1. Tests first

- [x] 1.1 New `tests/run.test.sh` with cases 1–7 in design.md "Tests" (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 Confirm cases 1, 2, 4, 5 and 6 fail on main's run.sh; say so in the commit body.

## 2. run.sh

- [x] 2.1 Read and check `ORCA_TEST_TIMEOUT` (default 600, `0` none, else exit 2); look up `timeout`/`gtimeout` once and print the no-limit notice when a limit is set and neither exists (design.md "Running one file").
- [x] 2.2 Run each file with `</dev/null`, under `timeout --kill-after=10s <limit>s` when available, in the background with an INT/TERM trap forwarding TERM to it, then wait.
- [x] 2.3 Name a timed-out file: `FAIL: <basename> timed out after <N>s` on 124/137 at or past the limit; other failures keep the generic line.
- [x] 2.4 Print `  took <N>s` after each file that ran and ` in <N>s` on the summary line (design.md "Output").
- [x] 2.5 Update run.sh's header comment for stdin, the limit and `ORCA_TEST_TIMEOUT`.

## 3. Docs and checks

- [x] 3.1 `README.md` Contributing: each file gets stdin from `/dev/null` and a 600 s limit, `ORCA_TEST_TIMEOUT` to change it (`0` for none).
- [x] 3.2 By hand, from a terminal: `ORCA_TEST_TIMEOUT=60 bash tests/run.sh` on a fixture that sleeps, press Ctrl-C; run.sh and the sleep both end and no temp dir is left. Say so in the commit body.
- [x] 3.3 Run `orca-lc gate`; it passes.

## 4. Review round 1

- [x] 4.1 design.md's signals bullet describes what run.sh does (`set -m` for every file, TERM to the group), with the decision under `## Decisions`.
- [x] 4.2 One helper in `tests/lib.sh` builds the PATH without `timeout`/`gtimeout`, used by `tests/run.test.sh` and `tests/gate.test.sh`; run.test.sh names the few commands run.sh needs, so Git Bash never copies every executable on PATH; gate.test.sh links all of them only where `setsid` exists, as before.

## 5. Review round 2

- [x] 5.1 Task 3.2's Ctrl-C check from a real terminal: run.sh under a pseudo-terminal, `^C` written to it so the line discipline sends SIGINT to the foreground group, with and without `timeout` on PATH; run.sh exits 130, the fixture's sleep is gone, no temp dir is left. Say so in the commit body.
- [x] 5.2 design.md's case 5 names `no_timeout_path` in `tests/lib.sh` and its named command list as the source of the no-timeout PATH.
- [x] 5.3 Cases 5 and 7 of `tests/run.test.sh` on Git Bash: work there, or skip with a stated reason; the choice under design.md `## Decisions`.
- [x] 5.4 run.sh runs only `*.test.sh` files and skips any other named file with a note, so `tests/lib.sh` or `tests/run.sh` passed by `orca-lc test-affected` can no longer make run.sh source itself without end; `tests/run.test.sh` case 8 covers it with a fixture, never run.sh itself.
