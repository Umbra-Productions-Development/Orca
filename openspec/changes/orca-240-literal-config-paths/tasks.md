## 1. Fix

- [x] 1.1 `bin/orca-lc` `wt_link`: iterate `linkPaths` with `while IFS= read -r p; do [ -n "$p" ] || continue; …; done < <(cfg '.linkPaths[]')`, body unchanged.
- [x] 1.2 `bin/orca-lc` `cmd_worktree` `up`: the same for the `envFiles` copy loop.
- [x] 1.3 `bin/orca-lc` `cmd_worktree` `down`: the same for the `linkPaths` removal loop.
- [x] 1.4 `README.md`: the `envFiles` and `linkPaths` rows say entries are literal paths relative to the repository root, no patterns.

## 2. Tests

- [x] 2.1 `tests/worktree.test.sh`: add the fixture and cases 1 to 3 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 2.2 Confirm cases 1 to 3 fail before 1.1–1.3 and pass after them.
- [x] 2.3 Run `orca-lc gate`; it passes. Tick "Verified on Linux" in the PR notes.

## 3. Review suggestions

- [ ] 3.1 `bin/orca-lc`: add `cfg_list` next to `cfg` as design.md "Fix" gives it; `wt_link`, the `up` envFiles loop and the `down` linkPaths loop read `< <(cfg_list linkPaths)` / `< <(cfg_list envFiles)` and drop their own `[ -n … ] || continue`, bodies otherwise unchanged.
- [ ] 3.2 `tests/worktree.test.sh`: after `down`, also assert the copied `*.env` stays (design.md "Tests" case 4) (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [ ] 3.3 `tests/worktree.test.sh`: add the empty entries to the literal-path fixture and assert `up`'s output holds no "is a real file" note (design.md "Tests" case 5); confirm that assert fails with the skip removed from `cfg_list` and passes with it.
- [ ] 3.4 Run `orca-lc gate`; it passes.
