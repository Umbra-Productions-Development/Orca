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

- **`tests/run.sh`**
  - checks its own `mktemp -d`.
  - runs each test file as its own process group, with stdin from `/dev/null`.
  - on TERM, HUP or INT, stops the running file's group before it removes `$root`, then exits 128+signal.
  - stops a finished file's leftover processes before it removes that file's temp dir.
- **`tests/lib.sh`**
  - refuses to start unless `$TMPDIR` is an existing directory.
  - adds `stop_file`, which prints why and ends the whole test file, even from inside `$(...)`.
  - adds `temp_dir <var>`, which accepts only a directory under `$ORCA_TEST_TMP` and stops the file otherwise.
- **`temp_dir` everywhere.** Every `$(mktemp -d)` in `tests/` goes through it: 26 sites in 13 test files, plus `new_repo`, the `links_ok` probe and `sandbox`.
- **New `tests/install-lib.sh`** takes `install.test.sh`'s machinery: `sandbox`, `one`, `both`, `wrap`, `stub`, `guard` and `inst`, plus what they need. With it:
  - `sandbox` stops the file when it cannot be built or HOME is not under `$d`.
  - `guard` rejects an empty `$d` and ends the case.
  - a new `reset_home` replaces the 15 `rm -rf "$HOME"` lines. Since 2026-12-14 it deletes nothing: it makes a new home dir in the sandbox and points `HOME` at it.
- **New `tests/temp-safety.test.sh`** holds the regression tests. They run under recording stubs only and cover:
  - `sandbox` with an unusable TMPDIR or a bad `mktemp` result.
  - a temp failure inside `$(new_repo)`.
  - a runner ended by TERM, HUP or INT.
  - a check of the tree for `$(mktemp` and `rm -rf "$HOME"` outside their helpers.
- **Extra safety (2026-12-14):**
  - **No HOME is ever deleted.**
    - `SANDBOX_HOME` is the test-owned name for the sandbox HOME.
    - `reset_home` makes `$d/home.<n>` and re-points `HOME`, `C` and `M` through one `point_home`.
    - `sandbox` moves the clone's dirs aside instead of deleting them.
    - The `links_ok` probe deletes nothing.
  - **One guarded delete.** A new `tests/safe-rm.sh` holds `safe_rm`, the only harness `rm` of a variable path. Before it deletes, it resolves symlinks and refuses:
    - `/`;
    - the real HOME and every dir above it;
    - anything outside the run's temp root;
    - any dir without the run's marker.

    run.sh and `one()` delete only through it, and a refusal keeps the dir and fails loudly.
  - **Marker and token.** run.sh makes a random token per run and writes it into `.orca-test-dir` in its root and in each file's dir; `sandbox` writes it into each sandbox dir. It records the real HOME as `ORCA_TEST_REAL_HOME` before lib.sh replaces HOME.
  - **`guard`** refuses an install whose HOME does not resolve inside the sandbox, or is the real HOME or a dir above it.
  - **No fork bomb.**
    - `tests/run.sh` runs only `*.test.sh` files, and FAILs any other argument without sourcing it.
    - A new optional `testFiles` config key filters what `orca-lc test-affected` passes to `testCommand`.
  - **Case 7 widened:** no `rm` of a whole `$HOME` or `$SANDBOX_HOME` anywhere under `tests/`, and no harness `rm` of a variable path outside `safe_rm`.
  - New regression cases for each of these, under the same recording stubs.
- **README Contributing** says the suite never deletes a HOME, and what guards the real one.

## Impact

- **Code:**
  - `tests/run.sh`, `tests/lib.sh` and `tests/install.test.sh`.
  - new `tests/install-lib.sh` and `tests/temp-safety.test.sh`.
  - the 13 test files with `$(mktemp -d)` sites.
  - new `tests/safe-rm.sh`; `tests/install-lib.sh` and `tests/base.test.sh`.
  - `bin/orca-lc`: `cmd_test_affected`, `init_defaults` and the help text, for `testFiles`.
  - `README.md` (the config table and Contributing), `orca.example.json` and `docs/daily-use.md`.
  - No change to `hooks/`, `install.sh` or any command or flag.
- **Behaviour:**
  - A test file that loses its temp root, or cannot build a sandbox, stops with a FAIL line. Today it carries on against `/`.
  - Stopping `tests/run.sh`, or a gate running it, stops the running test file before cleanup. It waits up to 10s for the file to exit, then KILLs it.
  - Test files read stdin from `/dev/null` and run in their own process group.
  - The suite never deletes a HOME. A harness delete that fails a check is refused and reported, and its dir is left behind.
  - `tests/run.sh <file>` FAILs any file whose name is not `*.test.sh`.
  - `testFiles`, when set, keeps non-matching files out of `orca-lc test-affected`. Left unset, test-affected behaves as today. `orca-lc init` writes it empty.
- **Overlaps:**
  - PR #342 (ORCA-340) and PR #296 change `tests/run.sh`, and #342 rewrites `one()`. Both rebase onto this change.
  - PR #325 (ORCA-302) changes `lib.sh`'s env clearing.
  - All three edit README line 173.
- **Follow-up outside the diff:** set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`, which is untracked (the shared dir). Until then, test-affected on Orca also passes the harness files, and run.sh FAILs them as not tests.
- **Out of scope:**
  - `install.sh`'s own unchecked `mktemp` calls. That is product code; a follow-up covers it.
  - Processes a test moves into a session of their own with `setsid`. No group kill reaches them.
