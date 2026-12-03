## Running one file

Today run.sh runs each file as `ORCA_TEST_TMP=… bash -c '. lib.sh; cd "$TMPDIR"; . file; [ "$fails" = 0 ] && : > ok'` and judges it only by the `.ok` marker. That stays; the command is wrapped:

- stdin: `</dev/null` on the per-file command, so every process the test starts inherits EOF.
- limit: `limit=${ORCA_TEST_TIMEOUT:-600}`. A value that is not a non-negative integer is an error: run.sh prints `run.sh: ORCA_TEST_TIMEOUT must be whole seconds, got '<v>'` and exits 2 before running any file. `0` means no limit.
- `t=$(command -v timeout || command -v gtimeout)`, looked up once. With a limit and `t`, the command runs as `"$t" --kill-after=10s "${limit}s" bash -c …`. With a limit and no `t`, run.sh prints once, before the first file, `run.sh: no timeout or gtimeout on PATH, files run without a limit` and runs the command bare, as `run_gate` does in `bin/orca-lc`.
- timed out: the wrapped command exits 124 (TERM) or 137 (KILL after `--kill-after`) and the file's elapsed seconds, plus 1 s of slack for `$SECONDS`' whole-second ticks as in `run_gate`, are at least the limit. Then the file's FAIL line is `  FAIL: <basename> timed out after <limit>s`, in place of the generic `failed asserts, or exited before its end`. A 124 or 137 before the limit is the test's own exit and the `.ok` marker decides, as today. The elapsed check mirrors `run_gate`'s.
- signals: `timeout` without `--foreground` moves itself and the test into a new process group, which a terminal's Ctrl-C no longer reaches. run.sh starts every file, with or without `t`, in the background under `set -m`, so the file always gets its own process group with default INT handling, as `run_gate` gives the gate; `timeout`, when there, keeps that group. run.sh records the pid and traps INT and TERM to send TERM to the whole group (`kill -TERM -- -<pid>`), then waits until the file is gone, as `run_gate` waits on the gate. After a trapped signal run.sh stops the loop, runs its EXIT trap (removing `$root`) and exits 130 for INT, 143 for TERM.

- only `*.test.sh`: a named file with any other name prints `== <basename>` and `  skipped: not a *.test.sh file`, and is not counted. `orca-lc test-affected` passes every changed file under `tests/`, `lib.sh` and `run.sh` included; run.sh sourced as a test sees the per-file command's arguments as its own and runs `run.sh` again, without end.

## Output

```
== base.test.sh
  took 5s
== install.test.sh
  FAIL: install.test.sh timed out after 600s
  took 610s
36/37 test files passed in 935s
```

- `  took <N>s` after every file that ran, from bash's integer `$SECONDS` (bash 3.2 on macOS has no `EPOCHREALTIME`). A file that fails the existence or syntax check prints no `took` line: it never ran.
- The summary line keeps its words and adds ` in <N>s`, the run's total.

## Tests

New `tests/run.test.sh`, written under `orca-lc test-lock on`. It writes fixture `*.test.sh` files into `$TMPDIR` and runs `"$ORCA_SRC/tests/run.sh" <fixture>` nested (its own `mktemp -d` lands under the outer `TMPDIR`). Cases:

1. stdin: a fixture runs `if read -r x; then fail "read '$x'"; fi`; run.sh is fed `echo data |`; the nested run passes.
2. timeout: `ORCA_TEST_TIMEOUT=1`, a fixture runs `sleep 30`; the nested run exits non-zero within 15 s and prints `FAIL: <fixture> timed out after 1s`. Skipped with a note when neither `timeout` nor `gtimeout` is on PATH.
3. a fixture exiting 124 on its own before the limit fails with the generic line, not `timed out`.
4. durations: a passing fixture's output has `took ` and the summary line ends with `s`.
5. no timeout on PATH: with a PATH that hides `timeout` and `gtimeout`, built by `no_timeout_path` in `tests/lib.sh` from a named list of the commands run.sh and lib.sh call (`bash dirname basename mkdir mktemp realpath rm chmod`), a passing fixture still passes and the output has the `no timeout or gtimeout` line.
6. bad value: `ORCA_TEST_TIMEOUT=abc` exits 2 and runs no file.
7. `ORCA_TEST_TIMEOUT=0`: a passing fixture passes and no `no timeout` line is printed.
8. a named file not ending in `.test.sh` (a fixture that would fail, never run.sh itself) is skipped with the note, and the run passes on the other fixture.

Cases 5 and 7 are skipped with a note on Git Bash (`uname -s` MINGW, MSYS or Cygwin): `no_timeout_path` matches plain names and links them, while Git Bash's commands end in `.exe` and its `ln -s` copies `bash.exe` away from `msys-2.0.dll`.

The Ctrl-C forwarding is checked by hand in tasks.md, not in the suite: it needs a job with default INT handling, which `tests/gate.test.sh` gets from `setsid` and `env --default-signal`, both absent on macOS and Git Bash.

## Decisions

- Each test file runs with stdin from `/dev/null`, so a read gets EOF — decided by: user (delegated: recommended option).
- Default per-file limit 600 s, not triage's 120 s nor the issue's 300 s: `install.test.sh` takes 169 s on main on a fast Linux box (345 s in a later full gate on the same box, still inside 600 s), so 120 s fails every gate and 300 s leaves under 2x for slower machines and Git Bash; 600 s still names the file long before `gateTimeoutMin`'s 30 minutes — decided by: user (delegated: recommended option).
- The limit is set by the `ORCA_TEST_TIMEOUT` environment variable in seconds, `0` for none, not a `.orca/config.json` key: run.sh is Orca's own test runner, not a feature Orca gives other projects — decided by: user (delegated: recommended option).
- With no `timeout` or `gtimeout` on PATH, files run without a limit after one notice line, as the gate does — decided by: user (delegated: recommended option).
- A file counts as timed out only on exit 124 or 137 with elapsed seconds at or past the limit, mirroring `run_gate`; its FAIL line names the file — decided by: user (delegated: recommended option).
- run.sh forwards INT and TERM to the running file, so Ctrl-C still stops a run once `timeout` puts the test in its own process group — decided by: user (delegated: recommended option).
- Durations print as `  took <N>s` per file plus a total on the summary line, integer seconds for bash 3.2 — decided by: user (delegated: recommended option).
- New `tests/run.test.sh` covers the runner through nested runs; Ctrl-C forwarding is a manual check — decided by: user (delegated: recommended option).
- Every file runs in its own process group (`set -m`), with or without `timeout`, and run.sh forwards INT and TERM as TERM to that group, not to the pid alone: one path for both cases, as `run_gate` does — decided by: apply, accepted in review of ORCA-166 code review round 1, finding orca-spec/orca-verifier design.md:9.
- Cases 5 and 7 of `tests/run.test.sh` skip with a note on Git Bash instead of building a no-timeout PATH there: Git Bash ships its own `timeout`, so the no-limit path matters on macOS and Linux, and a PATH of copied `.exe` files cannot be checked from Linux — decided by: apply, review round 2 finding portability/orca-complexity run.test.sh:37.
- run.sh skips any named file not ending in `.test.sh`: a test-affected run with `tests/run.sh` in the diff made run.sh source itself recursively until the process limit — decided by: apply, at the orchestrator's request after that run.
- No spec delta: test tooling only, no `orca-lc` behaviour changes — decided by: user (delegated: recommended option).

## Risks

- On Windows, `C:\Windows\System32\timeout.exe` is a different program; Git Bash puts its own `/usr/bin/timeout` first on PATH, as `run_gate` already assumes.
- A slow machine where `install.test.sh` passes 600 s fails the gate with that file named; `ORCA_TEST_TIMEOUT` raises the limit.
- Fixtures in `tests/run.test.sh` must not end in `.test.sh` inside `tests/`, or the outer run would pick them up; they live under `$TMPDIR`.
