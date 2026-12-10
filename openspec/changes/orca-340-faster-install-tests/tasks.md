Test files are locked by default. For every task that edits `tests/`, run `orca-lc test-lock on`, make the change, commit with the reason in the commit body ("#340: <what> — test infrastructure, not a weakened check"), then run `orca-lc test-lock off`. Never run a test file directly; use only `tests/run.sh`, `orca-lc test-affected`, or the gate.

## 0. Baseline

- [x] 0.1 On the unchanged branch (the base), on native Linux, record `time tests/run.sh tests/install.test.sh` and the wall time of `orca-lc gate --force`. Keep both figures for the PR description.

## 1. Snapshot

- [x] 1.1 `snapshot` skips `.git/objects` at any depth (design §1).
- [x] 1.2 `snapshot` hashes and reads modes in batches with an unchanged output format; `hcmd` falls back from `sha256sum` to `shasum -a 256`, and `h` uses it (design §2). Show once that the old and new `snapshot` give byte-identical output on a sandbox `$HOME` (and on a clone, once `.git/objects` lines are removed from the old output).
- [x] 1.3 `tests/run.sh tests/install.test.sh` passes, still in sequence; `t_checkout_legacy_link` takes seconds.

## 2. Case runner

- [x] 2.1 Add `run_case` and `cases_done` to `tests/lib.sh` (design §3): `.done` marker written by an outer subshell and carrying the status, running = no `.done`, oldest-first throttle on `ORCA_TEST_JOBS`, output buffered under `TMPDIR` and printed whole with its label in order, failures added to `fails`, both always return 0.
- [x] 2.2 In one commit: `install.test.sh`'s `one` calls `run_case` (`both` unchanged); the line-603 SKIP goes through `run_case` (design §3); and `tests/run.sh`'s sourced run calls `cases_done` after loading each file and before checking `fails` (design §4). That way no commit leaves trailing jobs uncollected.

## 3. run.sh

- [x] 3.1 Job count: validate `ORCA_TEST_JOBS`, or detect it with `nproc` → `getconf _NPROCESSORS_ONLN` → `sysctl -n hw.ncpu` → 1, and export it (design §4).
- [x] 3.2 Run files as background jobs with a `$root/N.done` marker, oldest-first throttle and ordered, whole output (design §4); per-file output, summary line and exit status as today.

## 4. Tests and docs

- [x] 4.1 Add `tests/run.test.sh` covering every point in design §5.
- [x] 4.2 `README.md`: the `ORCA_TEST_JOBS` sentence (design §6).

## 5. Verify

- [ ] 5.1 `tests/run.sh` passes on native Linux with link cases running: five times in a row with the default job count, once with `ORCA_TEST_JOBS` at twice the core count, and once with `ORCA_TEST_JOBS=1`. Any failure is a defect of this change. Fix it here, for a timed check by widening its margin (design §4, timed checks).
- [ ] 5.2 Temporarily flip one install case's expectation: `run.sh` reports `install.test.sh` failed and exits non-zero; revert.
- [ ] 5.3 Record `time tests/run.sh tests/install.test.sh` (default jobs and `ORCA_TEST_JOBS=1`) and the gate's wall time on the same machine as 0.1; put the before/after table in the PR description.
- [ ] 5.4 `orca-lc gate` passes.
