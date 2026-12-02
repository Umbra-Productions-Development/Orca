## Why

The test-edit lock in `hooks/pretool.sh` matches `testGlob` against the edited file's whole absolute physical path. With a directory glob such as `[/\\]tests[/\\]`, a repo cloned anywhere under a folder named `tests/` (`~/tests/myrepo/`) treats every file in it as a test, and while locked every edit in the repo is blocked (issue #141). Reproduced on main: a repo at `<scratch>/tests/myrepo` with `testGlob` `[/\\]tests[/\\]`, an Edit of `src/a.sh` exits 2 with `test file edit blocked`.

The same root cause is recorded four times under Risks in `openspec/changes/orca-115-test-lock-file-repo/design.md`: a relative `file_path` under a parent `tests/`, a repo reached through a link whose target path holds `/tests/`, a glob anchored to the repo root (`^tests/`) that never matches, and Windows globs written with `C:`.

## What Changes

- The test lock matches `testGlob` against the file's path relative to the Orca root that holds it (`froot`, the top of the file's worktree), instead of the absolute physical path. Both `rel` and `/rel` are tried; the file is a test when either matches. So `[/\\]tests[/\\]` keeps catching a top-level `tests/x.sh`, and `^tests/` now works.
- `rel` is `m` with the physical form of `froot` (`abspath "$froot" "$win"`) and one `/` stripped from its front. When `m` does not start with that prefix, the whole physical path `m` is matched, as on main: the lock fails closed.
- Everything else in the lock is unchanged: which repo, which marker, symlink and `..` handling, the block message, the leak scan.
- README's `testGlob` row says what the regex is matched against now. The `init_langs` comment in `bin/orca-lc` is checked against it.
- New test `tests/pretool-edit-lock-root.test.sh`.

## Impact

- Code: `hooks/pretool.sh`, the `test_lock` function only. Docs: `README.md` `testGlob` row. Tests: `tests/pretool-edit-lock-root.test.sh` (new).
- Behaviour: files in a repo under any directory named `tests/` (or matching any other glob part above the repo) are no longer treated as tests. A glob anchored to the repo root (`^tests/`) now matches. Existing globs that match a directory with a leading separator (`[/\\]tests[/\\]`, `(^|[/\\])tests[/\\]`) and suffix globs (`\.test\.tsx?$`) catch the same files inside the repo as before.
- Config keys, `orca-lc test-lock` and `orca.example.json` are unchanged.
- Out of scope: globs written with `\` separators on Windows (`rel` carries only `/`); the Stop hook; the leak scan.
