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

The goal: the suite never deletes a HOME, whatever else goes wrong. Every harness delete goes through one guarded `safe_rm`, which deletes only a directory carrying this run's marker, and only test files run.

- **New `tests/safe-rm.sh`** holds `safe_rm`, the only harness `rm` of a variable path. Before it deletes, it resolves symlinks and refuses:
  - `/`;
  - anything not strictly inside the run's temp root;
  - the real HOME and every dir above it;
  - any dir without the run's `.orca-test-dir` marker holding the run's token.

  A refusal keeps the dir and says why; the caller fails loudly.
- **`tests/run.sh`**
  - records the real HOME as `ORCA_TEST_REAL_HOME` and makes a random token per run;
  - refuses to start when `${TMPDIR:-/tmp}` does not resolve, and checks its own `mktemp -d`: the root must be a directory strictly inside the resolved TMPDIR;
  - marks its root and each file's dir with the token, and deletes them only through `safe_rm`. A refusal keeps the root and exits 1;
  - runs only `*.test.sh` files, and FAILs any other argument without sourcing it;
  - runs each test file as its own process group, with stdin from `/dev/null`;
  - stops a running file's group, on TERM, HUP or INT, before it removes its root, then exits 128+signal. It also stops a finished file's leftover processes before it removes that file's dir. A stop TERMs the group, KILLs it after 10s, and gives up 10s after the KILL: it names the group, keeps the root and exits 1.
- **`tests/lib.sh`**
  - refuses to start unless `$TMPDIR` is an existing directory and run.sh's env is set;
  - names the sandbox HOME `SANDBOX_HOME`;
  - adds `stop_file`, which prints why and ends the whole test file, even from inside `$(...)`;
  - adds `temp_dir <var>`, which accepts only a directory under `$ORCA_TEST_TMP` and stops the file otherwise.
- **`temp_dir` everywhere.** Every `$(mktemp -d)` in `tests/` but run.sh's root goes through it: 26 sites in 13 test files, plus `new_repo`, the `links_ok` probe and `sandbox`.
- **New `tests/install-lib.sh`** takes `install.test.sh`'s machinery: `sandbox`, `one`, `both`, `wrap`, `stub`, `guard` and `inst`, plus what they need. With it:
  - `sandbox` marks its dir, stops the file when it cannot be built or HOME is not under its dir, and moves the clone's dirs aside instead of deleting them;
  - `guard` refuses an install whose HOME does not resolve inside the sandbox, or is the real HOME or a dir above it;
  - a new `reset_home` replaces the 15 `rm -rf "$HOME"` lines. It deletes nothing: it makes a new home dir in the sandbox and points `HOME`, `C` and `M` at it through `point_home`;
  - `one()` deletes its sandbox only through `safe_rm`, and the `links_ok` probe deletes nothing.
- **`testFiles`**, a new optional config key, filters what `orca-lc test-affected` passes to `testCommand`.
- **New `tests/temp-safety.test.sh`** holds the regression tests. They run under recording stubs only, with the stub `rm` first on PATH, and cover:
  - `sandbox` with an unusable TMPDIR or a bad `mktemp` result, and a temp failure inside `$(new_repo)`;
  - a runner ended by TERM, HUP or INT;
  - a check of the tree: `$(mktemp` only in its helpers, no `rm` of a whole HOME anywhere under `tests/`, and no harness `rm` of a variable path outside `safe_rm`;
  - run.sh refusing a non-test file;
  - `safe_rm`'s refusals, `reset_home`, `guard`, the markers and run.sh's refusal;
  - run.sh giving up on a group that outlives its KILL.
- **README Contributing** says the suite never deletes a HOME, and what guards the real one.

## Impact

- **Code:**
  - `tests/run.sh`, `tests/lib.sh`, `tests/install.test.sh` and `tests/base.test.sh`.
  - new `tests/safe-rm.sh`, `tests/install-lib.sh` and `tests/temp-safety.test.sh`.
  - the 13 test files with `$(mktemp -d)` sites.
  - `bin/orca-lc`: `cmd_test_affected`, `init_defaults` and the help text, for `testFiles`.
  - `README.md` (the config table and Contributing), `orca.example.json` and `docs/daily-use.md`.
  - No change to `hooks/`, `install.sh` or any command or flag.
- **Behaviour:**
  - A test file that loses its temp root, or cannot build a sandbox, stops with a FAIL line. Before, it carried on against `/`.
  - Stopping `tests/run.sh`, or a gate running it, stops the running test file before cleanup. It waits up to 10s for the file to exit, then KILLs it. If anything is still there 10s after the KILL, run.sh names the group, keeps its temp root and exits 1.
  - Test files read stdin from `/dev/null` and run in their own process group.
  - The suite never deletes a HOME. A harness delete that fails a check is refused and reported, and its dir is left behind.
  - `tests/run.sh <file>` FAILs any file whose name is not `*.test.sh`.
  - `testFiles`, when set, keeps non-matching files out of `orca-lc test-affected`. Left unset, test-affected behaves as before. `orca-lc init` writes it empty.
- **Overlaps:**
  - PR #342 (ORCA-340) and PR #296 change `tests/run.sh`, and #342 rewrites `one()`. Both rebase onto this change.
  - PR #325 (ORCA-302) changes `lib.sh`'s env clearing.
  - All three edit README line 173.
- **Follow-up outside the diff:** set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`, which is untracked (the shared dir). Until then, test-affected on Orca also passes the harness files, and run.sh FAILs them as not tests.
- **Out of scope:**
  - `install.sh`'s own unchecked `mktemp` calls. That is product code; a follow-up covers it.
  - Processes a test moves into a session of their own with `setsid`. No group kill reaches them.
  - Ending a process that outlives its KILL. run.sh gives up on it, names its group and keeps its temp root.
  - gate.test.sh's `signal_gate`, which signals a recorded pid without checking that it is still the fixture's. Cases 6 and 13 add that check for their own recorded pids, and follow-up #351 covers `signal_gate`.
  - The window between the `kill -0` check and the overrun KILL of run.sh's own group in cases 6 and 13. The KILL stays as it is here; follow-up #352 owns a better solution.
  - Left out after PR #350's local review, by the user: handling a failed `rm`, the signal gap at `pid=$!`, `guard`'s `$d` check, and the suggested simplifications.
