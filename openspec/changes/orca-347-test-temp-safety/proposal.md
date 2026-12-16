## Why

`tests/install.test.sh` can run `rm -rf /home` (issue #347). It did on 2026-12-14 and deleted a user's whole home directory while review sessions ran the suite. Four things line up:

- `sandbox()` never checks `d=$(mktemp -d)`. When `mktemp` fails, `$d` is empty and HOME becomes `/home`.
- The guard `case $HOME in "$d"/*` then matches every absolute path, so it passes.
- `fail` only counts a failure; it doesn't stop the case.
- 15 lines then run `rm -rf "$HOME"`.

`mktemp` fails whenever a test file outlives its temp root. `tests/run.sh` removes `$root` in an EXIT trap, and a TERM, HUP or INT sent to the runner never reaches the test file's shell. About 30 other `$(mktemp -d)` calls in `tests/` are unchecked too.

On 2026-12-14 the user asked for more: the suite must never delete a critical HOME, whatever else goes wrong. On the same day, `orca-lc test-affected` fork-bombed this branch:

- It passes every file `codegraph affected` lists to `testCommand`, `bash tests/run.sh`.
- `tests/run.sh` was among them.
- run.sh sourced itself about 8,300 levels deep.

## What Changes

The goal: the suite never deletes a HOME, whatever else goes wrong. Every harness delete goes through one guarded `safe_rm`, which deletes only a directory carrying this run's marker, and only test files run. Nothing in the harness waits on a timer, and a process group is signalled only while a process run.sh controls is alive in it.

- **New `tests/safe-rm.sh`** holds `safe_rm`, the only harness `rm` of a variable path. Before it deletes, it resolves symlinks and refuses:
  - `/`;
  - anything not strictly inside the run's temp root;
  - the real HOME and every dir above it;
  - any dir without the run's `.orca-test-dir` marker holding the run's token.

  A refusal keeps the dir and says why; the caller fails loudly.
- **`tests/run.sh`**
  - refuses to start when TERM is ignored on entry;
  - records the real HOME as `ORCA_TEST_REAL_HOME` and makes a random token per run;
  - refuses to start when `${TMPDIR:-/tmp}` does not resolve, and checks its own `mktemp -d`: the root must be a directory strictly inside the resolved TMPDIR;
  - marks its root and each file's dir with the token, and deletes them only through `safe_rm`. A refusal keeps the root, says why on run.sh's stderr, in the signal handler too, and exits 1. There is no EXIT trap: the root goes only at the normal end and in the signal handler;
  - skips any argument that is not a `*.test.sh`, uncounted and never sourced, with `SKIP: <file> is not a test file`; before that, an argument whose real path `realpath` cannot give is a counted FAIL, whatever its name;
  - runs each test file under an anchor: a `bash -c` wrapper started under `set -m`, so it leads the file's own process group, with stdin from `/dev/null`. The anchor binds its arguments to readonly names on its first line, so a test cannot move the path its marker goes to. The anchor runs the test in the foreground, as one side of a pipeline, so the test keeps INT and QUIT at their default on bash 3.2 too, when run.sh itself has them there. A watcher on the pipeline's other side sets its traps and writes `ready` before the test starts: the test side starts the test only once it has read `ready`, and a watcher gone before that makes the file a FAIL without running it. The watcher KILLs the group at once on a signal to it and when the test side ends, and the anchor KILLs the group again as its last act, so nothing the file left in its group outlives it;
  - signals a file only through the job table (`%%`), never by a saved pid. On any of HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS it KILLs the running file's group, waits for the anchor with `wait %%`, removes its root and exits 128+signal. Its handler ignores every listed signal first, so a repeat cannot run it twice. Both of its waits are `wait %% 2>/dev/null`, so a finished anchor leaves the job table: at that wait, or on bash 5.3.20 at bash's next fork after it. Until then `%%` names the dead anchor's group id, a window design.md Risks accepts. In run.sh and `safe_rm` a redirection sits only on a builtin or an external command, never on a function call or a compound command, so the handler writes on run.sh's own stderr wherever the signal lands. `safe_rm`'s locals carry a prefix, so a handler run inside it, at a file's own delete, reads run.sh's own root and base. A signal that lands just as the anchor dies can still print bash's `Killed` line for it.
- **`tests/lib.sh`**
  - refuses to start unless `$TMPDIR` is an existing directory and run.sh's env is set;
  - names the sandbox HOME `SANDBOX_HOME`;
  - adds `stop_file`, which prints why and KILLs the whole test file's group, the anchor included, even from inside `$(...)`;
  - adds `temp_dir <var>`, which accepts only a directory under `$ORCA_TEST_TMP` and stops the file otherwise;
  - adds one writer for every stub that hands a call on to a real tool. It walks the caller's PATH when it writes, and a stub run again by the program it handed the call to hands it on to the next program of that name on that PATH. With none left it exits 126, and with none at all 127. It refuses a tool name that is not a shell name, and a path holding a `'` stays one word in the stub.
- **The guard line.** All 31 `tests/*.test.sh` files carry one identical line as their first line that is neither blank nor a comment. It stops the file unless lib.sh has sandboxed HOME, printing `run via tests/run.sh`. It replaces the guards in install-keep.test.sh and install-config-dir.test.sh. `tests/install-lib.sh` carries the same line.
- **`temp_dir` everywhere.** Every `$(mktemp -d)` in `tests/` but run.sh's root goes through it: 26 sites in 13 test files, plus `new_repo`, the `links_ok` probe and `sandbox`.
- **New `tests/install-lib.sh`** takes `install.test.sh`'s machinery: `sandbox`, `one`, `both`, `wrap`, `stub`, `guard` and `inst`, plus what they need. With it:
  - `sandbox` marks its dir, stops the file when it cannot be built or HOME is not under its dir, and moves the clone's dirs aside instead of deleting them;
  - `guard` refuses an install whose HOME or `CLAUDE_CONFIG_DIR` does not resolve inside the sandbox, or is the real HOME or a dir above it, through one shared check with the same messages for both;
  - a new `reset_home` replaces the 15 `rm -rf "$HOME"` lines. It deletes nothing: it makes a new home dir in the sandbox and points `HOME`, `C` and `M` at it through `point_home`;
  - `one()` deletes its sandbox only through `safe_rm`, and the `links_ok` probe deletes nothing;
  - `wrap` and copy mode's `ln` write their stubs through lib.sh's writer, as do install.test.sh's `shasum`, `readlink` and `jq` stubs and temp-safety.test.sh's `mktemp`, `sleep` and `cat` stubs. No stub has a `command -v` path baked in, so an `rm` guard on the caller's PATH can no longer loop install.test.sh's copy cases.
- **New `tests/temp-safety.test.sh`** holds the regression tests. They run under recording stubs only, with the stub `rm` first on PATH, and cover:
  - `sandbox` with an unusable TMPDIR or a bad `mktemp` result, and a temp failure inside `$(new_repo)`;
  - a runner ended by TERM, HUP or INT (case 6; its bounded waits are #352's). On bash 3.2 its INT round passes only because the anchor leaves the test's INT at its default;
  - a check of the tree: `$(mktemp` and `` `mktemp `` only in their helpers, and the guard line in every test file. Its HOME-`rm` and harness-`rm` rules go only if a behaviour test catches each of their mutations;
  - run.sh skipping a non-test file;
  - `safe_rm`'s refusals, `reset_home`, `guard` for HOME and `CLAUDE_CONFIG_DIR`, the markers and run.sh's refusal;
  - run.sh's own `mktemp -d` checks under a stub `mktemp`;
  - the stop before the delete, on TERM and on USR1, and the anchor's final KILL, through a probe `rm` that asks whether the file still has a live process;
  - run.sh refusing to start with TERM ignored;
  - a TERM the file sends to its own group, which the anchor turns into the group KILL;
  - a stub handing on past a program that runs it again, under a stand-in guard that refuses a second entry, so a loop ends in a FAIL, never a hang;
  - a watcher gone before `ready`, which makes the file a FAIL without running it;
  - a refused root delete in the signal handler, whose two lines reach run.sh's stderr;
  - a repeated signal while the handler runs, which runs it once;
  - a signal at a file's own delete, which still deletes the root;
  - a test that runs `set --` or assigns the anchor's names, which cannot move the marker;
  - the writer refusing a name that is not a shell name, and a candidate whose path holds a `'`.
- **README Contributing** says the suite never deletes a HOME, what guards the real one, and only what the tree check checks.

## Requirements

The change has `skip_specs: true`, so the requirements it changes are written here, not as a spec delta.

### Requirement: run.sh stops a file by KILL through the job table

`tests/run.sh` SHALL start each test file's anchor under `set -m`, SHALL signal it only through `%%`, and SHALL wait for it only with `wait %%`. Between the anchor's death and its job leaving the table, `%%` still names the dead anchor's group id; design.md Risks accepts those windows. The anchor SHALL bind its arguments to readonly names before the test runs, SHALL refuse to run the file unless it leads its own process group, SHALL run the test in the foreground, SHALL start the test only after its watcher has set its traps, SHALL KILL its own group at once on a signal to the group, and SHALL end with `kill -KILL 0`. Nothing SHALL wait on a timer, poll, or keep a pid.

#### Scenario: a file leaves a process behind
- **WHEN** a test file ends and leaves a background child in its group
- **THEN** the anchor KILLs the child before run.sh deletes the file's dir, and the file keeps its own result

#### Scenario: run.sh is signalled while a file runs
- **WHEN** run.sh receives TERM while a test file runs
- **THEN** it sends `kill -KILL %%`, waits for the anchor with `wait %%`, and only then deletes its root

#### Scenario: a signal to the file's group
- **WHEN** a test file sends TERM to its own group and has left a child that ignores TERM
- **THEN** the anchor KILLs the group, the child included, before run.sh deletes the file's dir, and the file counts as a FAIL

#### Scenario: INT at its default
- **WHEN** a test file runs under run.sh, on bash 3.2 too, and run.sh itself has INT and QUIT at their default
- **THEN** the test starts with INT and QUIT at their default, as it would at a prompt

#### Scenario: stop_file
- **WHEN** a test file calls `stop_file`
- **THEN** `kill -KILL -- "-$$"` ends the test, its subshells and the anchor, and run.sh counts the file as a FAIL

#### Scenario: the watcher is gone before the test starts
- **WHEN** the anchor's watcher ends before it has written `ready`
- **THEN** the anchor prints `run.sh: <file>: its watcher ended before the test started; not run`, the test never runs, and run.sh counts the file as a FAIL

#### Scenario: a test that sends INT to its own group
- **WHEN** a test traps INT and, as its first act, sends INT to its own group
- **THEN** the group is KILLed at once and the test does not run on

#### Scenario: a test that rebinds the anchor's arguments
- **WHEN** a test runs `set -- x x "$TMPDIR/none/ok" x` at its top level, or assigns `_anchor_ok`
- **THEN** after `set --` the file still passes, its marker written where run.sh looks; the assignment fails with `readonly variable`, the file counts as a FAIL, and nothing is written where the test pointed

### Requirement: a sandbox stub never hands a call back to the program that ran it

Each stub that hands a call on to a real tool and runs on a PATH of stubs, in install-lib.sh's sandbox and in install.test.sh and temp-safety.test.sh, SHALL be written by lib.sh's one writer, from the candidates on the caller's PATH at write time, and SHALL have no `command -v` path baked in. A stub run again by the program it handed the call to SHALL hand the call to the next candidate, and with none left SHALL print `wrap: <name>: each <name> on the caller's PATH ran the sandbox's <name> again` and exit 126. A stub with no candidate SHALL print `wrap: <name>: not on the caller's PATH` and exit 127. The writer SHALL name no path and no tool of its own, SHALL refuse a name that is not a shell name, and SHALL write each candidate so that a path holding a `'` stays one word.

#### Scenario: a guard ahead of the real tool
- **WHEN** the caller's PATH has, ahead of the real `rm`, a guard that runs the first `rm` on its own PATH, and install.sh runs `rm` on a PATH of stubs
- **THEN** the guard runs once, the real `rm` runs next, and the call exits 0

#### Scenario: only the guard
- **WHEN** the guard is the only `rm` on the caller's PATH
- **THEN** the stub prints the 126 line and exits 126, and the guard ran once

#### Scenario: no such tool
- **WHEN** the caller's PATH has no program of the stub's name
- **THEN** the stub prints the 127 line and exits 127

#### Scenario: a name that is not a shell name
- **WHEN** the writer is asked for a stub named `a-b`
- **THEN** it prints `wrap: a-b: not a shell name`, writes no stub, and returns 1

#### Scenario: a candidate path with a quote
- **WHEN** the only real `rm` on the caller's PATH lies in a directory whose name holds a `'`
- **THEN** the stub runs that `rm`

### Requirement: run.sh handles every listed fatal signal

`tests/run.sh` SHALL trap each of HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS that the platform knows, with one handler that ignores repeats, stops the running file, deletes the root and exits 128+signal. The handler SHALL delete the root wherever the signal lands, a file's own delete included, except inside the root's own delete at the normal end once that delete has removed the root's marker: there the root is refused and kept, and run.sh exits 1 (design.md Risks). It SHALL refuse to start when TERM is ignored on entry.

#### Scenario: a listed signal
- **WHEN** run.sh receives USR1 while a file runs
- **THEN** it stops the file's group, deletes its root and exits 128 plus USR1's number (138 on Linux), with no FAIL line and no summary

#### Scenario: a repeat while the handler runs
- **WHEN** run.sh receives HUP while its handler for TERM deletes the root
- **THEN** the handler runs once: the root is deleted once and run.sh exits 143

#### Scenario: a signal at a file's own delete
- **WHEN** run.sh receives TERM while it deletes a finished file's dir
- **THEN** it deletes its root and exits 143, with no `refused` or `kept` line

#### Scenario: TERM ignored on entry
- **WHEN** run.sh starts with TERM ignored
- **THEN** it prints `run.sh: TERM is ignored on entry; not started`, exits 1, and runs and deletes nothing

### Requirement: run.sh deletes its root in exactly two places

`tests/run.sh` SHALL have no EXIT trap. It SHALL delete its root through `safe_rm` only at the normal end and in the signal handler after it has KILLed the running file's group and `wait %%` has reaped the file's anchor.

#### Scenario: a refused root delete on a signal
- **WHEN** run.sh receives TERM while a file runs, and its root's marker holds another token
- **THEN** it prints `safe_rm: refused <root>: its .orca-test-dir holds another token` and `run.sh: kept <root>` on its stderr, keeps the root, and exits 1

#### Scenario: an unlisted end
- **WHEN** run.sh is ended by KILL or by a signal outside the list
- **THEN** its root stays in TMPDIR, and the anchor still KILLs its own group when the test ends

### Requirement: every test file starts with the guard line

Each `tests/*.test.sh` SHALL have `[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }` as its first line that is neither blank nor a comment. `tests/install-lib.sh` SHALL carry the same line before its first command.

#### Scenario: a direct run
- **WHEN** a test file is run or sourced without `tests/run.sh`
- **THEN** it prints `run via tests/run.sh` and stops before anything else runs: run directly it exits 1, sourced it returns 1

#### Scenario: a guard that fails under run.sh
- **WHEN** the guard line fails in a file that `tests/run.sh` sources
- **THEN** it sets `fails=1` and returns from the file, so the anchor writes no marker and the file counts as a FAIL

#### Scenario: a stray export
- **WHEN** only `ORCA_TEST_TMP` is set and HOME is not `$ORCA_TEST_TMP/home`
- **THEN** the file stops the same way

#### Scenario: install-lib.sh run directly
- **WHEN** `tests/install-lib.sh` is run without `tests/run.sh`, as root too
- **THEN** it prints `run via tests/run.sh`, exits 1 and writes nothing

### Requirement: run.sh skips a file that is not a test

`tests/run.sh` SHALL first resolve each existing argument's real path with `realpath`; an argument whose real path cannot be read SHALL be a counted FAIL, never a skip, whatever its name. Only then SHALL it skip an argument whose name, or whose real path's name, does not end in `.test.sh`: it SHALL print `SKIP: <file> is not a test file` with the path as given, SHALL not count or source it, and SHALL add `, K skipped` to the summary.

#### Scenario: only non-tests named
- **WHEN** run.sh is given only `tests/lib.sh`
- **THEN** it prints `SKIP: tests/lib.sh is not a test file` and `0/0 test files passed, 1 skipped`, and exits 0

#### Scenario: a bare run with no test file
- **WHEN** run.sh runs with no argument and no `*.test.sh` stands beside it
- **THEN** it prints `FAIL: no such file` and exits 1

#### Scenario: realpath fails
- **WHEN** run.sh is given `tests/help.test.sh` and `realpath` fails or is missing from PATH
- **THEN** it prints `FAIL: realpath failed` for that file and exits 1

### Requirement: one check guards HOME and CLAUDE_CONFIG_DIR

`guard` SHALL run one shared check on HOME and, when set, `CLAUDE_CONFIG_DIR`: each resolved value SHALL lie strictly under the resolved `$d` and SHALL be neither the real HOME nor a dir above it, with the same messages for both. A `CLAUDE_CONFIG_DIR` that does not exist yet SHALL resolve through its nearest existing parent, and a `.` or `..` after that parent SHALL be refused.

#### Scenario: a config dir that climbs out
- **WHEN** `CLAUDE_CONFIG_DIR` is `$d/x/../..`, or a symlink in `$d` to a dir outside, or the real HOME
- **THEN** `guard` fails the case and install.sh never runs

#### Scenario: a config dir not made yet
- **WHEN** `CLAUDE_CONFIG_DIR` is `$d/cfg` and `$d/cfg` does not exist
- **THEN** `guard` passes it

## Impact

- **Code:**
  - `tests/run.sh`, `tests/lib.sh` (with the stub writer), `tests/install.test.sh` (three stubs through the writer) and the guard line in every `tests/*.test.sh`.
  - new `tests/safe-rm.sh`, `tests/install-lib.sh` and `tests/temp-safety.test.sh`.
  - the 13 test files with `$(mktemp -d)` sites.
  - `README.md` Contributing.
  - `bin/orca-lc`, `orca.example.json`, `docs/daily-use.md` and README's config table stay as on base, and `tests/base.test.sh` keeps no `testFiles` case.
  - No change to `hooks/`, `install.sh` or any command or flag.
- **Behaviour:**
  - A test file that loses its temp root, or cannot build a sandbox, stops with a FAIL line. Before, it carried on against `/`.
  - Stopping `tests/run.sh`, or a gate running it, KILLs the running test file's group at once, before cleanup. There is no grace period: run.sh owns every temp dir, so a test has nothing to clean up.
  - Test files read stdin from `/dev/null` and run in their own process group, and nothing a file leaves in that group outlives it.
  - A test file starts only after its watcher is ready; a watcher gone before that is a FAIL.
  - A tool shim on the caller's PATH that runs the first program of its name, such as an `rm` guard, no longer loops the sandbox's stubs: the call reaches the next program of that name, or fails with 126.
  - The suite never deletes a HOME. A harness delete that fails a check is refused and reported, and its dir is left behind.
  - `tests/run.sh <file>` skips any file whose name is not `*.test.sh`.
  - A test file run directly stops at its guard line.
- **Overlaps:**
  - PR #342 (ORCA-340) and PR #296 change `tests/run.sh`, and #342 rewrites `one()`. Both rebase onto this change.
  - PR #325 (ORCA-302) changes `lib.sh`'s env clearing.
  - All three edit README line 173.
- **Out of scope:**
  - A process that starts its own process group or session survives the stop: `orca-lc gate`'s own `set -m` group (`bin/orca-lc:159`), `setsid` (`gate.test.sh:60`), and temp-safety case 6's nested run.sh, started under `set -m` (`temp-safety.test.sh:110`). Case 6's is the one a stop meets most: a stop of the outer run.sh while temp-safety.test.sh runs leaves the nested run.sh, its anchor and the fixture's `sleep 47` running in the deleted root for up to 47 s. #354 owns the class. Case 6's own fix is #352's, after this change merges.
  - A run.sh ended by an unlisted signal or by KILL keeps its root in TMPDIR.
  - A KILL, or a signal the anchor does not trap, sent to a file's anchor alone from outside run.sh (the OOM killer, for one): its test runs on and run.sh deletes the file's dir under it. Closing it takes a poll and a kept pid, which this change rules out (design.md Risks).
  - `testFiles`, the filter in `orca-lc test-affected` itself: #301.
  - gate.test.sh's `signal_gate` (:57-66), which signals through a saved pid: #351. In gate.test.sh this change touches only :28, which makes `HERDR_STUB` with `temp_dir`, and the guard line.
  - temp-safety case 6's bounded waits, its signal to run.sh's pid and its overrun KILL: #352. They stay as they are here.
  - `install.sh`'s own unchecked `mktemp` calls. That is product code; a follow-up covers it.
  - The `command -v` stubs that run with their own directory ahead of the caller's full PATH: base.test.sh:108, leak-check.test.sh:266 and role-sessions.test.sh:212 and :257, and role-sessions.test.sh:206's copy of `bash`. No tool they wrap has a shim on the hosts seen; a follow-up may move them to the writer.
  - Held by the user until this round is developed and reviewed: `clone-dirs` and the probe dir, `SANDBOX_HOME`, `sandbox`'s final HOME check, `reset_home`'s checks, `temp-safety.test.sh:8`'s wording, README's "never set TMPDIR", case 10's real PATH, design.md's length, the small simplifications and the PR body.
  - Left out after PR #350's local review, by the user: handling a failed `rm`, `guard`'s `$d` check, and the suggested simplifications.
