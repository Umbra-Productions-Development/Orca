## Why

`tests/run.sh` runs each test file with the caller's stdin and no time limit (issue #166). Reproduced on main: a test file that runs `read` gets whatever the caller's stdin carries and blocks until that stdin closes, and a file that never ends holds the whole run with nothing naming it. Run from a terminal, a test that reaches `orca-lc init` without `--yes` or `install.sh`'s prompt waits on the keyboard. Under `orca-lc gate`, stdin is already `/dev/null` (`run_gate`), but a hung file still runs until `gateTimeoutMin` (30 minutes) and the gate reports only `ORCA_GATE_TIMEOUT`, with no file named.

Measured on main, files take from under a second to 169 s (`install.test.sh`), about 330 s in all; nothing shows which file the time goes to (#72).

## What Changes

- Each test file runs with stdin from `/dev/null`: a test that reads stdin gets EOF.
- Each test file runs under `timeout` (or `gtimeout`) with a per-file limit, 600 s by default, set in seconds by the `ORCA_TEST_TIMEOUT` environment variable; `0` sets no limit. A file past the limit is stopped (TERM, then KILL 10 s later) and fails with `  FAIL: <file> timed out after <N>s`.
- With neither `timeout` nor `gtimeout` on PATH, files run without a limit and run.sh prints one line saying so.
- A Ctrl-C or TERM to run.sh stops the running test file too, though `timeout` puts it in its own process group.
- After each file, run.sh prints `  took <N>s` (whole seconds), and the summary line gives the total.
- New `tests/run.test.sh` drives run.sh on fixture files; README's Contributing paragraph names the limit and the variable.

## Impact

- Code: `tests/run.sh` only. Tests: new `tests/run.test.sh`; `tests/lib.sh` gains `no_timeout_path`, which `tests/gate.test.sh` now uses for its no-timeout PATH. Docs: `README.md` (Contributing).
- Behaviour: run.sh output gains a duration per file and a total; a file reading stdin now sees EOF instead of the caller's input. No `orca-lc` command, flag or config key changes; `orca.example.json` and `orca-lc help` are unaffected.
- Out of scope: making the gate faster or running only some files (#72); the gate's own timeout handling.
