## 1. Fix

- [x] 1.1 `bin/orca-lc` `wt_link`: iterate `linkPaths` with `while IFS= read -r p; do …; done`, body unchanged. (Task 3.1 later moved the input to `cfg_list linkPaths` and the empty-entry skip into it.)
- [x] 1.2 `bin/orca-lc` `cmd_worktree` `up`: the same for the `envFiles` copy loop (input `cfg_list envFiles` since 3.1).
- [x] 1.3 `bin/orca-lc` `cmd_worktree` `down`: the same for the `linkPaths` removal loop (input `cfg_list linkPaths` since 3.1).
- [x] 1.4 `README.md`: the `envFiles` and `linkPaths` rows say entries are literal paths relative to the repository root, no patterns.

## 2. Tests

- [x] 2.1 `tests/worktree.test.sh`: add the fixture and cases 1 to 3 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 2.2 Confirm cases 1 to 3 fail before 1.1–1.3 and pass after them.
- [x] 2.3 Run `orca-lc gate`; it passes. Tick "Verified on Linux" in the PR notes.

## 3. Review suggestions

- [x] 3.1 `bin/orca-lc`: add `cfg_list` next to `cfg` as design.md "Fix" gives it; `wt_link`, the `up` envFiles loop and the `down` linkPaths loop read `< <(cfg_list linkPaths)` / `< <(cfg_list envFiles)` and drop their own `[ -n … ] || continue`, bodies otherwise unchanged.
- [x] 3.2 `tests/worktree.test.sh`: after `down`, also assert the copied `*.env` stays (design.md "Tests" case 4) (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 3.3 `tests/worktree.test.sh`: add the empty entries to the literal-path fixture and assert `up`'s output holds no "is a real file" note (design.md "Tests" case 5); confirm that assert fails with the skip removed from `cfg_list` and passes with it.
- [x] 3.4 Run `orca-lc gate`; it passes.
