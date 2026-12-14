## Why

`tests/install.test.sh` can run `rm -rf /home` (issue #347). It did on 2026-12-14 and deleted a user's whole home directory while review sessions ran the suite. Four things line up:

- `sandbox()` never checks `d=$(mktemp -d)`. When `mktemp` fails, `$d` is empty and HOME becomes `/home`.
- The guard `case $HOME in "$d"/*` then matches every absolute path, so it passes.
- `fail` only counts a failure; it doesn't stop the case.
- 15 lines then run `rm -rf "$HOME"`.

`mktemp` fails whenever a test file outlives its temp root. `tests/run.sh` removes `$root` in an EXIT trap, and a TERM, HUP or INT sent to the runner never reaches the test file's shell. About 30 other `$(mktemp -d)` calls in `tests/` are unchecked too.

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
  - a new `reset_home` replaces the 15 `rm -rf "$HOME"` lines.
- **New `tests/temp-safety.test.sh`** holds the regression tests. They run under recording stubs only and cover:
  - `sandbox` with an unusable TMPDIR or a bad `mktemp` result.
  - a temp failure inside `$(new_repo)`.
  - a runner ended by TERM, HUP or INT.
  - a check of the tree for `$(mktemp` and `rm -rf "$HOME"` outside their helpers.
- **README Contributing** says the suite deletes and recreates its sandbox HOME, and what guards the real one.

## Impact

- **Code:**
  - `tests/run.sh`, `tests/lib.sh` and `tests/install.test.sh`.
  - new `tests/install-lib.sh` and `tests/temp-safety.test.sh`.
  - the 13 test files with `$(mktemp -d)` sites.
  - `README.md`.
  - No change to `bin/`, `hooks/`, `install.sh` or any command.
- **Behaviour:**
  - A test file that loses its temp root, or cannot build a sandbox, stops with a FAIL line. Today it carries on against `/`.
  - Stopping `tests/run.sh`, or a gate running it, stops the running test file before cleanup. It waits up to 10s for the file to exit, then KILLs it.
  - Test files read stdin from `/dev/null` and run in their own process group.
- **Overlaps:**
  - PR #342 (ORCA-340) and PR #296 change `tests/run.sh`, and #342 rewrites `one()`. Both rebase onto this change.
  - PR #325 (ORCA-302) changes `lib.sh`'s env clearing.
  - All three edit README line 173.
- **Out of scope:**
  - `install.sh`'s own unchecked `mktemp` calls. That is product code; a follow-up covers it.
  - Processes a test moves into a session of their own with `setsid`. No group kill reaches them.
