## Why

On a case-insensitive filesystem (macOS APFS by default, NTFS on Windows, WSL's `/mnt/c`, Linux casefold mounts), an Edit or Write of `src/foo.TEST.ts` or `x_TEST.go` changes the existing `foo.test.ts` or `x_test.go`. The test lock in `hooks/pretool.sh` matches `testGlob` with `grep -qE` against the path `m` as typed (only existing directories go through `cd -P`, and the basename never does), so the case-sensitive glob misses and the edit passes (issue #229).

#306 (v0.2) will replace the edit-time lock with a commit-time check that closes this by construction. The user chose to patch it now with the smallest sound change.

## What Changes

- In `test_lock` (`hooks/pretool.sh`, the `testGlob` match), when the physical path `m` exists and its case-swapped spelling (ASCII letters below the repo root swapped with `tr a-zA-Z A-Za-z`, the root left as written) differs from `m` and names the same file (`[ "$swapped" -ef "$m" ]`), the filesystem there is case-insensitive and `testGlob` is matched with `grep -qiE`, ignoring case only below the repo root. Otherwise it is matched with `grep -qE`, as today.
- README's `testGlob` row says the regex is matched ignoring case where the file sits on a case-insensitive filesystem.
- New cases in `tests/pretool-edit-lock.test.sh`: Edit, Write and MultiEdit of an existing test file under a differently-cased name are blocked, skipped where `touch a; [ -e A ]` is false; and, run where those skip (a case-sensitive filesystem), a case-variant name is not blocked, whether it names no file or a file of its own beside the test.

## Impact

- Code: `hooks/pretool.sh`, the `testGlob` match in `test_lock`. Docs: `README.md` (`testGlob` row). Tests: `tests/pretool-edit-lock.test.sh`.
- Behaviour: on a case-sensitive filesystem nothing changes. On a case-insensitive one, the part of an existing file's path below the repo root, basename and directories alike, is judged as if spelled the way the glob expects; the root keeps its case.
- The issue's "Verified on macOS" criterion cannot be checked on the Linux machine this is built on: the case-insensitive cases skip there. It stays open for a macOS run.
- Out of scope: a new file whose case-variant name matches no existing test (#306); `NotebookEdit`; the Bash branch.
