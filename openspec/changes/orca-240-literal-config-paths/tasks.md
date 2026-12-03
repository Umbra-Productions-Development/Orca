## 1. Fix

- [x] 1.1 `bin/orca-lc` `wt_link`: iterate `linkPaths` with `while IFS= read -r p; do [ -n "$p" ] || continue; …; done < <(cfg '.linkPaths[]')`, body unchanged.
- [x] 1.2 `bin/orca-lc` `cmd_worktree` `up`: the same for the `envFiles` copy loop.
- [ ] 1.3 `bin/orca-lc` `cmd_worktree` `down`: the same for the `linkPaths` removal loop.
- [ ] 1.4 `README.md`: the `envFiles` and `linkPaths` rows say entries are literal paths relative to the repository root, no patterns.

## 2. Tests

- [ ] 2.1 `tests/worktree.test.sh`: add the fixture and cases 1 to 3 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [ ] 2.2 Confirm cases 1 to 3 fail before 1.1–1.3 and pass after them.
- [ ] 2.3 Run `orca-lc gate`; it passes. Tick "Verified on Linux" in the PR notes.
