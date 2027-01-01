## 0. Before apply

- [ ] 0.1 Round 2 answers (Q12-16) are folded into design.md, tasks.md and the spec by propose.

## 1. hooks/pretool.sh

- [ ] 1.1 Add `read_target` beside `absdir`, as design.md "read_target" describes: cd options, `$PWD`/`$HOME`/`~+` expansion, the unresolvable rules (including tilde forms and CDPATH), logical vs physical `..`, and existence. `absdir` stays unchanged.
- [ ] 1.2 `git_seg`/`git_targets`: route every `cd`, `-C`, `--git-dir`, `--work-tree`, `GIT_DIR=` and `GIT_WORK_TREE=` target through `read_target`. Track `HOME=`/`PWD=`/`CDPATH=`/`GIT_DIR=`/`GIT_WORK_TREE=` as design.md "Tracked values" says. Carry the resolved dir and the candidate set, and print the candidate lines for push and commit.
- [ ] 1.3 `gate_push`: on unresolvable lines, collect every stale candidate and block once, with the message in design.md (up to 10 dirs, then `+ <N-10> dirs`). Resolved lines keep today's message.
- [ ] 1.4 Start of the hook: for Bash, a failing `cd "$cwd"` no longer exits. Keep `cwd` as given and set `root` empty. Other tools keep `exit 0`.
- [ ] 1.5 Confirm `absdir`, `main_seg`, `main_targets`, `main_union` and the first `gate_push` over `main_union push` are byte-identical to main.

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [ ] 2.1 `tests/hook-push.test.sh`: every refused and allowed case in design.md "Tests".
- [ ] 2.2 Confirm the refused cases fail on main and pass with section 1.
- [ ] 2.3 Run `orca-lc test-affected`, then `orca-lc gate`.
