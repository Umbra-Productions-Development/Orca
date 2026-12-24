## Why

`tests/install.test.sh` is the slowest part of `orca-lc gate`: in one measured run through `tests/run.sh`, its 101 sandboxed case runs (57 case functions, most in both copy and link mode) took 395 s, one file and one case at a time (issue #340). Three causes:

- `t_checkout_legacy_link` (121 s) snapshots a full `git clone` of the checkout twice. About 3,000 of the clone's ~3,200 entries sit under `.git`, nearly all of them in `.git/objects`, so the case slows down as the repo's history grows.
- `snapshot` runs `sha256sum`, `ls` and `cut` once per path, so one snapshot of a non-trivial tree starts thousands of processes. Every case pays this on `$HOME`.
- `tests/run.sh` runs the files, and `install.test.sh` runs its cases, strictly one after another, leaving the other cores idle.

## What Changes

- `snapshot` in `tests/install.test.sh` skips `.git/objects` (at any depth). The rest of `.git` (`config`, `HEAD`, refs, the index, hooks) stays in the snapshot, so a commit, a moved ref or a changed config still shows up.
- `snapshot` hashes files in batches (`find … -exec <hash> {} +`) and reads modes in batches (`find … -exec ls -ld {} +`), with the same output format. It uses `sha256sum`, or `shasum -a 256` where `sha256sum` is missing.
- `tests/lib.sh` gains a parallel case runner, `run_case <label> <cmd…>` and `cases_done`. It runs up to `ORCA_TEST_JOBS` cases at once. Each case's output is printed whole, with its label, in the original order, and each case's failures are added to `fails`. `install.test.sh`'s `one` and `both` use it.
- `tests/run.sh` works out the job count once and exports it as `ORCA_TEST_JOBS`: a valid `ORCA_TEST_JOBS` from the environment, otherwise `nproc`, then `getconf _NPROCESSORS_ONLN`, then `sysctl -n hw.ncpu`, then 1. It rejects an invalid value before running anything. It runs up to that many files at once, prints each file's output whole in the original order, and calls `cases_done` after loading each file and before checking `fails`.
- New `tests/run.test.sh` runs `run.sh` on small fake test files to check the ordering, failure propagation, `ORCA_TEST_JOBS=1` and the rejection of invalid values.
- `README.md` gains one sentence on `ORCA_TEST_JOBS`, and two sentences of its temp-safety paragraph change with it: the KILL caveat names the runner's job, and the rule against setting `ORCA_TEST_*` by hand exempts `ORCA_TEST_JOBS`.

## Impact

- Tests: `tests/install.test.sh`, `tests/lib.sh`, `tests/run.sh`, new `tests/run.test.sh`. Test files are locked by default, so apply unlocks them with `orca-lc test-lock on|off` and gives the reason in each commit body.
- Docs: `README.md` (one sentence next to the existing `bash tests/run.sh` line, and two edits to the temp-safety paragraph after it).
- No change to `bin/orca-lc`, `install.sh`, the hooks, or any command, flag or config key. `ORCA_TEST_JOBS` is a test-runner environment variable only.
- Gate time drops. The before and after times for `install.test.sh` are measured on the same machine and recorded in the PR.
- No spec delta: the test runner is development tooling, not Orca behaviour.
- Out of scope: one job pool shared between `run.sh` and the case runner (about 2J concurrent processes at peak is accepted, since only `install.test.sh` uses the case runner); splitting other test files into cases.
