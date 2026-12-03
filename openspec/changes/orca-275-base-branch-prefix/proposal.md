## Why

`pick_base` in `bin/orca-lc` reads `baseBranch` and builds two names from it: the fetch refspec `+refs/heads/<baseBranch>:refs/remotes/origin/<baseBranch>` and the ref `refs/remotes/origin/<baseBranch>`. A config that writes the remote prefix, `"baseBranch": "origin/main"`, asks origin for a branch named `origin/main` (the fetch fails) and looks up `refs/remotes/origin/origin/main` (missing). `pick_base` then falls through to the local ref `origin/main`, which nothing fetched, and labels it `local; fetch failed`. Every `evidence`, `test-affected` and new-branch `worktree up` in such a repo measures against, or cuts from, a stale base (issue #275).

Reproduced on main (2026-12-02) in a scratch clone with `"baseBranch":"origin/main"` and upstream one commit ahead: `orca-lc evidence` wrote `Base: origin/main (local; fetch failed)`, and its merge base was the old `origin/main`, not upstream's tip.

`orca-lc stack` reads the same key and builds `origin/$base` in `stack add` (`orcaParentTip`) and `stack rebase` (`--onto`), so it doubles the prefix too, and it stores `origin/main` as a branch's parent.

## What Changes

- One reader, `base_branch`, returns `baseBranch` (default `main`) with one leading `origin/` removed. `pick_base` and `cmd_stack` call it instead of `cfg '.baseBranch' main`.
- `orca-lc init`, run on a config whose `baseBranch` carries `origin/`, proposes the value without it, so a rerun repairs the file.
- README's `baseBranch` row says the value is a branch name, and that a leading `origin/` is dropped.
- Tests: `evidence` and `worktree up` cases with a prefixed `baseBranch` in `tests/base.test.sh`; a `stack add` case in `tests/stack.test.sh`; an `init` case in `tests/init.test.sh`.

## Impact

- Code: `bin/orca-lc` (new `base_branch`; `pick_base`, `cmd_stack`, `cmd_init`'s proposal for `baseBranch`). Tests: `tests/base.test.sh`, `tests/stack.test.sh`, `tests/init.test.sh`. Docs: README config table.
- Behaviour: with `baseBranch` unprefixed, nothing changes. With `origin/<b>`, every command behaves as with `<b>`. No command, flag or config key changes.
- Out of scope: other remotes' prefixes (`upstream/main`) and validating `baseBranch` against the remote; `orcaParent` values already stored as `origin/main` by an earlier `stack add` are left as they are, and `stack prs` still opens such a branch's PR with `--base origin/main` (a bug that predates this change; no code change here).
