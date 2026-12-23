## Context

`tests/temp-safety.test.sh` case 7 (`:125-155`) fails with two messages, reproduced on main at 9376166 with `tests/run.sh tests/temp-safety.test.sh`:

```
  FAIL: $(mktemp or `mktemp outside temp_dir; use temp_dir <var> from lib.sh:
workflows.test.sh:202::d=$(mktemp -d)
  FAIL: the guard line is not the first line that is neither blank nor a comment in:
workflows.test.sh: shopt -s nullglob
```

Both rules come from the orca-347-test-temp-safety change: design.md "The guard line" and "`temp_dir <var>`".

## The guard line

Inserted after the header comment (`tests/workflows.test.sh:1-4`), before `shopt -s nullglob` (`:5`), exactly as case 7 reads it (`tests/temp-safety.test.sh:146-148`):

```
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
```

The header comment stays above it, as in the other 31 test files.

## The temp dir

`d=$(mktemp -d)` (`:202`) becomes `temp_dir d`. `temp_dir` (`tests/lib.sh:49-57`) assigns `d` only when `mktemp -d` gave a non-empty directory under `$ORCA_TEST_TMP/`, and otherwise stops the file. lib.sh is sourced before the test file under `tests/run.sh`, so `temp_dir` is defined there. `d` is set at the file's top level, outside any function, and no `_temp_dir_` name is used in the file. The file never deletes `$d`; run.sh's temp root removal still cleans it up.

## Verification

- `tests/temp-safety.test.sh` passes, and `tests/workflows.test.sh` still passes, both through the runner (`orca-lc test-affected` or `tests/run.sh <file>`), never `bash tests/x.test.sh`.
- `orca-lc gate` passes on the branch.

## Decisions

- Put the guard line first in `tests/workflows.test.sh`, before `shopt -s nullglob`, below the header comment. — decided by: user
- Replace `d=$(mktemp -d)` (`:202`) with `temp_dir d` from `tests/lib.sh`. — decided by: user
- No grilling: the user settled the fix in the handoff, and the issue's Fix and Acceptance sections set the scope. — decided by: user
