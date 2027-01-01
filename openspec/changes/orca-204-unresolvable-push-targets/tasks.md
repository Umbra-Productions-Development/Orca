## 1. hooks/pretool.sh

- [x] 1.1 `tokenize`: record the operators before each segment (`;` or newline, `&&`, `||`, `|`, `&`, `(`, `)`), in order, in a new array only the new reading uses, as design.md "Operators in `tokenize`" says. Add the array to `_treset` and to every `local S_W S_P S_R S_H S_HEAD` list. `S_W` does not change: `{` and `}` stay words. Main's copy is untouched.
- [x] 1.2 `git_seg`/`git_targets`: apply design.md "Whether a cd took effect": restore the dir and candidates at `)`; read `{`/`}` in command position as group delimiters, with a piped or backgrounded group uncertain; treat a cd as uncertain (both dirs as candidates) in a pipeline, in a list ended by a single `&`, directly after `||`, or after `&&` once its chain ends; and keep a cd in the same `&&` chain as the push, or first in its list, certain, unless its list ends with a single `&` (a push inside that list included).
- [x] 1.3 Add `read_target` beside `absdir`, as design.md "read_target" describes: cd options, `$PWD`/`$HOME`/`~+` expansion, the unresolvable rules (including tilde forms and CDPATH), logical vs physical `..`, and existence. A relative target from an uncertain dir stays unresolvable and adds the joined candidates that exist. `absdir` stays unchanged.
- [x] 1.4 `git_seg`/`git_targets`: route every `cd`, `-C`, `--git-dir`, `--work-tree`, `GIT_DIR=` and `GIT_WORK_TREE=` target through `read_target`. Track `HOME=`/`PWD=`/`CDPATH=`/`GIT_DIR=`/`GIT_WORK_TREE=` as design.md "Tracked values" says. Carry the resolved dir and the candidate set, clear the set on a certain cd to a resolvable absolute target, and print the candidate lines for push and commit.
- [x] 1.5 `gate_push`: on unresolvable lines, collect every stale candidate and block once, with the message in design.md (up to 10 dirs, then `+ <N-10> dirs`). A cd that may not have taken effect, backgrounded or not, gets its own wording and ways out, as design.md says. Resolved lines keep today's message.
- [x] 1.6 Start of the hook: for Bash, a failing `cd "$cwd"` no longer exits. Keep `cwd` as given and set `root` empty. Other tools keep `exit 0`.
- [x] 1.7 Confirm `absdir`, `main_seg`, `main_targets`, `main_union` and the first `gate_push` over `main_union push` are byte-identical to main.

## 2. Tests (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 2.1 `tests/hook-push.test.sh`: every refused and allowed case in design.md "Tests", including "cd that may not have taken effect". `(cd <stale>); git push` from a non-Orca cwd is asserted refused. In `tests/hook-tool-advice.test.sh`, `{ cat f; }` gets the same tool advice as on main.
- [x] 2.2 Confirm the refused cases fail on main and pass with section 1.
- [x] 2.3 Run `orca-lc test-affected`, then `orca-lc gate`.
