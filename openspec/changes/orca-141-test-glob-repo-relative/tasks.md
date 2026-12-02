## 1. hooks/pretool.sh

- [x] 1.1 In `test_lock`, after `glob` is read: physical root `rp` from `abspath "$froot" "$win"` (else `froot`); when `m` starts with `$rp/`, candidates are `rel=${m#"$rp/"}` and `/$rel`, otherwise `m` alone. Block when `glob` matches any candidate and the marker is missing (design.md "The match").
- [x] 1.2 Reword the comment above the match (`# testGlob always matches the physical path m …`) and the branch comment `its testGlob, its test lock` if needed, so they say the glob sees the repo-relative path.

## 2. Docs

- [x] 2.1 `README.md` `testGlob` row: the text in design.md "Docs".
- [x] 2.2 Check `bin/orca-lc`'s `init_langs` comment and `orca-lc help` for wording about what `testGlob` matches; change only if it now reads wrong.

## 3. Tests

- [x] 3.1 Add `tests/pretool-edit-lock-root.test.sh` with the cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 3.2 Run `orca-lc test-affected`, then `orca-lc gate`; all pass, `tests/pretool-edit-lock.test.sh` and `tests/pretool-edit-lock-worktree.test.sh` unchanged.
- [x] 3.3 Verify on native Linux: a repo cloned under `~/…/tests/<repo>` with `[/\\]tests[/\\]`, locked: an Edit of a source file passes, an Edit under its `tests/` is blocked.
