## Why

The PreToolUse push gate reads `cd`, `git -C`, `--git-dir` and `--work-tree` arguments as literal text (issue #204). `absdir` (`hooks/pretool.sh:55`) joins the argument to the current dir as written. A target such as `$(git rev-parse --show-toplevel)`, `"$PWD"` or a dir that does not exist therefore names no Orca repo. `gate_push` (`hooks/pretool.sh:458`) skips it as "not an Orca repo", and the push runs with a stale gate. A payload cwd that does not exist makes the hook `exit 0` before any check (`hooks/pretool.sh:10`).

Reproduced on main at f652654. In a worktree whose gate is stale, a plain `git push` is refused (rc=2), and each of these is allowed (rc=0):
- `cd "$(git rev-parse --show-toplevel)" && git push`
- `git -C "$PWD" push`, `git -C "$(pwd)" push`
- `cd $PWD && git push`, `R=.; git -C "$R" push`
- `cd nonexistent-dir; git push`
- ``cd `pwd` && git push``, `cd "${PWD}" && git push`, `cd ~nobody && git push`
- `git --git-dir="$PWD/.git" push`, `git --work-tree="$X" push`, `cd -P . && git push`
- `git -C /abs/orca push` with a payload cwd that does not exist
- `(cd /tmp); git push`, `cd /tmp | true; git push`, `cd /tmp & git push`, `true || cd /tmp; git push`, `false && cd /tmp; git push`; and, from a non-Orca cwd, `{ cd <orca>; }; git push`

## What Changes

- The new reading of `hooks/pretool.sh` gets one path reader, `read_target`, beside `absdir`. It is the single place that reads a `cd`, `-C`, `--git-dir`, `--work-tree`, `GIT_DIR=` or `GIT_WORK_TREE=` target. For each target it returns either one resolved dir, or the target as *unresolvable* with its candidate dirs.
- A target is unresolvable when:
  - it holds `$` or a backtick left after the `$PWD`/`$HOME` expansion
  - it holds a glob or brace character
  - it uses a tilde form other than `~`, `~/` and `~+`
  - it is `cd -` or carries an unknown `cd` option
  - it is a relative `cd` under CDPATH
  - it is a literal dir that does not exist at hook time
  - it is relative, and the dir it starts from is not known for certain
- An unresolvable target is judged against every candidate: the last resolved dir before it (which starts as the payload cwd) and the payload cwd. The push is refused if any candidate is an Orca repo with a stale gate. The block message names every argument it could not resolve and every cd that may not have taken effect, and lists every stale candidate.
- `$PWD`, `${PWD}`, `$HOME`, `${HOME}` and `~+` are expanded without eval. So are `HOME=`/`PWD=` values set earlier in the same command, where bash would use them. One set after `&&` is known only until its `&&` chain ends, and one set inside a list ended by a single `&` only until that list ends.
- `cd -L`, `-P`, `-e`, `-@` and `--` are skipped, so the real operand is read. `..` is read logically by default and physically under `-P`, as bash does.
- `GIT_DIR=`/`GIT_WORK_TREE=` (as a prefix, as an earlier statement, or exported) are read like `--git-dir`/`--work-tree`.
- A cd that bash does not carry forward no longer moves the new reading's dir:
  - A cd inside `( … )` ends at the `)`.
  - A cd that may not have run carries both dirs as candidates: one in a pipeline, one in a list ended by a single `&` (bare, `{ … }` or `( … )`, at any depth, and for a push inside that list whose directory depends on the cd, also within a `bash -c` or `sh -c`, which is stricter than main and bash), one directly after `||`, or one after `&&` once its chain has ended.
  - `{ … }` is read as a group, so a cd inside it is seen. In a piped or backgrounded group it may not have run.
  - `tokenize` records the operators between segments for this.
- For Bash, a payload cwd that does not exist no longer exits the hook: absolute targets are still judged.
- `main_seg`, `main_targets` and `absdir` stay exactly as on main, so main's refusals are all kept (PR #144 union rule).
- `tests/hook-push.test.sh` gets a case for every form above, plus the allowed cases.

## Impact

- Code: `hooks/pretool.sh` only: the new helper, `git_seg`/`git_targets`, a per-segment operator array from `tokenize`, `gate_push`'s message, and the start-of-hook cwd handling.
- Tests: `tests/hook-push.test.sh`, `tests/hook-commit.test.sh` and `tests/hook-tool-advice.test.sh` (test lock).
- The gate refuses more: a push from a stale Orca cwd whose target the hook cannot read is refused, even when that target is a plain repo. The ways out are running the gate or naming the directory literally. A push whose directory depends on a cd in a list that ends with a single `&` is refused the same way (`cd /plain && git push &`, `(cd /plain && git push) &`, `bash -c 'cd /plain && git push' &`); the ways out are running it without the `&`, or naming the repo with a literal absolute `-C`, which stays judged against that repo only (`git -C /plain push &`).
- ORCA-230 (Windows path forms) waits for this change and adds its forms inside `read_target`, not `absdir`.
- Still open, and not in this change: a `cd "$X"` into a *different* Orca repo (#68, pre-push hook); pushes the hook does not see as git at all (wrappers and `pushd`, #380); Edit/Write with a missing cwd (#381).
