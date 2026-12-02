## 1. bin/orca-lc

- [x] 1.1 `repo_wts`: replace `awk '/^worktree /{print $2}'` with `sed -n 's/^worktree //p'`. Nothing else changes.

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 2.1 Add `tests/worktree-path-space.test.sh` with the cases in design.md "Tests": main checkout and worktree under a directory with a space; `peers` lists both fake agents; `notify abc1-propose` and `notify ABC-1 --role propose` reach `abc1-propose`.
- [x] 2.2 Confirm the new test fails without task 1.1 and passes with it.
- [ ] 2.3 Run `orca-lc test-affected` and the gate (`orca-lc gate`); all pass on Linux.
