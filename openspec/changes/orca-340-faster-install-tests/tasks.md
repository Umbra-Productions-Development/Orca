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

- [x] 5.1 `tests/run.sh` passes on native Linux with link cases running: five times in a row with the default job count, once with `ORCA_TEST_JOBS` at twice the core count, and once with `ORCA_TEST_JOBS=1`. Any failure is a defect of this change. Fix it here, for a timed check by widening its margin (design §4, timed checks).
- [x] 5.2 Temporarily flip one install case's expectation: `run.sh` reports `install.test.sh` failed and exits non-zero; revert.
- [x] 5.3 Record `time tests/run.sh tests/install.test.sh` (default jobs and `ORCA_TEST_JOBS=1`) and the gate's wall time on the same machine as 0.1; put the before/after table in the PR description.
- [x] 5.4 `orca-lc gate` passes.

## 6. PR #342 review

Each task follows the test-lock rule above; the commit body cites the review comment it answers.

- [x] 6.1 `tests/run.test.sh`: remove the top-level `wait_for`; write the helper once to `$RT/wait_for.sh` and source it from `slow.test.sh` instead of its pasted copy (design §5, Q17).
- [x] 6.2 `tests/run.test.sh`: add the case-level parallel check. Under `rt 2`, an earlier `run_case` waits for a marker a later one writes and prints that it saw it. Assert the run passes and the output shows both cases in order (design §5, Q16). Show once, by hand, that it fails with `ORCA_TEST_JOBS=1`, and put that in the commit body.
- [x] 6.3 `tests/lib.sh`: replace `_rc_running` / `_rc_oldest` with one `_rc_scan` that sets the running count and the oldest running job in variables; `run_case` and `cases_done` use it (design §3, Q18).
- [x] 6.4 `tests/run.sh`: the same single `scan` replaces `running` and the scan in `wait_oldest`; the killed-file fallback and `trap - INT` stay as they are (design §4, Q18). The rebuild onto #350 later dropped `run.sh`'s `trap - INT`: a slot traps INT through `slot_signal` (design §4, Q21 corrected).
- [x] 6.5 `tests/install.test.sh`: `snapshot`'s comment gets the worked example (one `D`/`H`/`L`/`M` input line each and the output lines, with the eight dropped `ls -ld` fields marked) and the note that fifos, sockets and devices print no line; the merge code does not change (design §2, Q19).
- [x] 6.6 `tests/install.test.sh`: a one-line comment above the t_perms `if` says the SKIP goes through `run_case` to print in order with the buffered case output (design §3, Q20).
- [x] 6.7 `tests/run.sh` passes three times in a row with the default job count and once with `ORCA_TEST_JOBS=1`; then `orca-lc gate` passes.

## 7. Local review of PR #342

Each task follows the test-lock rule above; the commit body cites the local review finding it answers (by path, not by sha).

- [x] 7.1 `tests/install.test.sh` `snapshot`: the awk `/^H /` rule splits at the first space and drops one leading space or `*` from the path (design §2, Q26). Show once, by hand on a scratch tree, that `hcmd=(sha256sum -b)` gives the same `snapshot` output as `hcmd=(sha256sum)` with `links_ok=1`, and put that in the commit body.
- [x] 7.2 `tests/install.test.sh` `snapshot` comment: in the worked example, mark the size field with a single `^` under the `6`, not `^^` (Q31).
- [x] 7.3 `tests/run.sh` `wait_oldest`: when the file has no `.done` after `wait`, append `  FAIL: file job ended without a status` to the entry's log, then write `o<k>.bad` and `o<k>.done`; no `.ok` is checked (design §4, Q29; wording matched to §4 after the rebuild on #350). No test (as Q22).
- [x] 7.4 `tests/run.sh` passes with the default job count and with `ORCA_TEST_JOBS=1`; then `orca-lc gate` passes.

## 8. No timers in run.test.sh (Q40 overruled, 2026-12-23)

Each task follows the test-lock rule above; the commit body cites decision Q40 or Q41 and the user's answer of 2026-12-23.

- [x] 8.1 `tests/run.test.sh`: `par.test.sh` becomes the fifo check in design §5, "Waiting without timers": `mkfifo "$RT/par.fifo"`, the `wait` function that closes fd 8 and then runs `builtin wait`, w reading one line by path, `exec 8>` between the two `run_case` calls, and m writing `mark` on fd 8 or printing `m: no writer`. The asserts and the expected output stay as they are. Show once, by hand, that the fake file run through `tests/run.sh` with `ORCA_TEST_JOBS=1` exits 1 at once with `FAIL: w: m had not started while w ran` and `m: no writer`, with no hang, and put that output in the commit body (Q40).
- [x] 8.2 `tests/run.test.sh`: `slow.test.sh` becomes `echo slow-1; sleep 1; echo slow-2`, and `fast.test.sh` becomes `echo fast-1` plus the `[ -f /dev/stdout ]` line that prints `fast-2 buffered` or `fast-2 live` (design §5). The expected output becomes `== slow.test.sh`, `slow-1`, `slow-2`, `== fast.test.sh`, `fast-1`, `fast-2 buffered`, `2/2 test files passed`. Then remove the `$RT/wait_for.sh` heredoc and its comment, since no fake file sources it any more. Show once, by hand, that `ORCA_TEST_JOBS=1` prints `fast-2 live`, and put that in the commit body (Q41).
- [x] 8.3 `grep -n 'wait_for\|sleep 0.1' tests/run.test.sh` finds nothing. `tests/run.sh` passes three times in a row with the default job count and once with `ORCA_TEST_JOBS=1`. Then `orca-lc gate` passes.

## 9. Local review of the no-timers rebuild

Each task follows the test-lock rule above where it edits a test file; the commit body cites the decision and the local review finding it answers (by path, not by sha).

- [x] 9.1 `tests/run.test.sh`: `nodone.test.sh` becomes `f() { fail late; }` plus its `run_case "-- late" f` line, with no `sleep 0.5`; its asserts stay (design §5, "Keep-alive margins", Q42). The other margins (`three.test.sh`, `seq.test.sh`, `x.test.sh`/`y.test.sh`, `slow.test.sh`) stay as they are.
- [x] 9.2 `tests/lib.sh`: one comment line at `_rc_wait` saying it must call plain `wait` (not `builtin wait` or `command wait`), because `run.test.sh`'s `par.test.sh` defines `wait` as a function to release its waiter under a serial throttle (design Risks, Q44). Comment only; no code change.
- [x] 9.3 `tests/run.sh` passes with the default job count and with `ORCA_TEST_JOBS=1`; then `orca-lc gate` passes.
