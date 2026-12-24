## 1. bin/orca-lc

- [x] 1.1 `repo_wts`: replace `awk '/^worktree /{print $2}'` with `sed -n 's/^worktree //p'`. Nothing else changes.

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 2.1 Add `tests/worktree-path-space.test.sh` with the cases in design.md "Tests": main checkout and worktree under a directory with a space; `peers` lists both fake agents; `notify abc1-propose` and `notify ABC-1 --role propose` reach `abc1-propose`.
- [x] 2.2 Confirm the new test fails without task 1.1 and passes with it.
- [x] 2.3 Run `orca-lc test-affected` and the gate (`orca-lc gate`); all pass on Linux.

## 3. Review fixes (PR #292 review)

- [x] 3.1 `tests/worktree-path-space.test.sh`: the run.sh guard line as first non-comment line, and `temp_dir tmp` for `$(mktemp -d)`, so `tests/temp-safety.test.sh` case 7 passes for it (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 3.2 design.md and proposal.md: correct the reason newline paths stay out of scope (`git worktree list --porcelain` prints paths raw; a newline splits the record). The decision stays.
- [x] 3.3 Run `orca-lc gate` on the head rebased onto main.
- [x] 3.4 proposal.md and design.md: correct the claim that `repo_wts` is the only parser of `git worktree list` output; `hooks/stop.sh` parses it too and already keeps spaces. The decision stays.
