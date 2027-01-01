## Normalising baseBranch

New helpers next to `pick_base`. The rule lives once, in `bare_base`, which takes the value; `base_branch` reads the config through it, and `init` calls it too (below):

```bash
bare_base() { local b="${1#origin/}"; echo "${b:-main}"; }
base_branch() { bare_base "$(cfg '.baseBranch' main)"; }
```

- Only `origin/` is removed, and only once. Orca fetches from and compares against `origin` everywhere, so `origin/` is the only prefix that means "the remote" here; removing any `<word>/` would break real branch names such as `release/1.0`.
- A value that is exactly `origin/` becomes empty; `bare_base` then returns `main`, as for an unset key (`${b:-main}` after the strip).
- No warning is printed: the value is read on every `evidence`, `test-affected` and `stack` call, and a warning each time is noise; `init` repairs the file instead (below).

Callers:

- `pick_base`: `base_name=$(base_branch)` replaces `base_branch=$(cfg '.baseBranch' main)`; the variable it sets for its callers is `base_name`, so it no longer shares the function's name. Fetch, ref lookup, local fallback and labels are unchanged, so `worktree up`'s die message names the normalised branch.
- `cmd_stack`: `base=$(base_branch)` replaces `base=$(cfg '.baseBranch' main)`. `stack add`'s "a stack starts on a ticket branch" check, the stored `orcaParent`, `orcaParentTip`'s `origin/$base`, and `stack rebase`'s `origin/$base` all then use the bare name.

No other reader exists: `grep -n baseBranch bin/orca-lc hooks/` finds only these two, `init`'s default and `init`'s detection (which already strips `origin/` from `origin/HEAD`).

## init

`cmd_init` proposes an existing key's value as is. For `baseBranch` only, a string value starting with `origin/` is proposed through `bare_base`, the same function `base_branch` uses (one rule, not a second copy in jq), so `init --yes` or Enter at the prompt writes the bare name. Any other value is proposed unchanged.

## Docs

README config table, `baseBranch` row: "Branch new worktrees start from, as a branch name (`main`); a leading `origin/` is dropped".

## Tests

Test edits: `orca-lc test-lock on`, reason in the commit body, `test-lock off`.

1. `tests/base.test.sh`, **evidence, prefixed baseBranch**: `stale_repo` with config `{"baseBranch":"origin/main"}` (the fixture's `new_repo` takes the config). `orca-lc evidence` writes `Base: origin/main (fetched)`, the merge base is `git rev-parse origin/main`, and `upstream.txt` is not in the changed files. Fails before the fix (`local; fetch failed`).
2. `tests/base.test.sh`, **worktree up, prefixed baseBranch**: as the existing refspec case 7 with the prefixed config: `orca-lc worktree up T-2` prints `base origin/main (fetched)` and the new worktree holds `upstream.txt`.
3. `tests/stack.test.sh`, **stack add, prefixed baseBranch**: a repo with `"baseBranch":"origin/main"`, `stackTool` `git`; on a ticket branch `stack add two` records `branch.<ticket branch>.orcaParent` as `main`, and `stack add` on `main` is still refused with "ticket branch".
4. `tests/init.test.sh`, **existing prefixed baseBranch**: a config with `"baseBranch":"origin/develop"`; `init --yes` writes `develop`.
5. `tests/base.test.sh` and `tests/init.test.sh`, **baseBranch exactly `origin/`** (review round 2): `evidence` writes `Base: origin/main (fetched)`; `init --yes` writes `main`, and an existing empty `baseBranch` stays empty.
6. `tests/base.test.sh`, **test-affected, prefixed baseBranch** (review round 2): `origin/main` set back to the stale local main and a refspec without main, as in case 2; `test-affected` lists `mine.txt` and not `upstream.txt`.
7. `tests/stack.test.sh`, **stack rebase, prefixed baseBranch** (review round 2): after main grows on the remote, `stack rebase` puts the stack on `origin/main` (before the fix it died on `origin/origin/main`).
8. `tests/stack.test.sh`, **stack add through gh-stack, prefixed baseBranch** (review round 3): with the gh stub's gh-stack installed and `"baseBranch":"origin/main"`, `stack add` runs `gh stack init --base main`, not `--base origin/main`.
9. `tests/stack.test.sh`, **stack rebase after every branch merged, prefixed baseBranch** (review round 3): with `stackTool` `git` and `"baseBranch":"origin/main"`, once every branch of the stack is merged, `stack rebase` stays on its branch, as main's #191 (PR #299) has it since the rebase onto main, and its hint reads `next: git checkout main`, never `origin/main` (before the fix it named `origin/main`).

## Decisions

- Normalise rather than reject a prefixed value — user (delegated: recommended option): it repairs configs already in the wild (Orca's own carried `origin/main`), and the triage suggestion and the issue's first option agree.
- Strip only a leading `origin/`, once — user (delegated: recommended option): orca-lc only ever talks to `origin`; a general `<remote>/` strip would mangle branch names with a slash.
- One helper, `base_branch`, read by `pick_base` and `cmd_stack` — user (delegated: recommended option): `stack` doubles the prefix the same way, so fixing only `pick_base` leaves the bug half fixed.
- No runtime warning; `init` proposes the stripped value so a rerun repairs the file — user (delegated: recommended option).
- Existing `orcaParent` values stored as `origin/main` are not migrated — user (delegated: recommended option): `stack rebase` treats a parent that is not the base branch as a plain ref and rebases onto it, and `origin/main` resolves. `stack prs` does not: it passes the stored parent to `gh pr create --base` / `gh pr edit --base`, so such a branch's PR asks GitHub for a base named `origin/main`. That bug predates this change and is out of scope; no code change here (review round 3).
- Tests extend `base.test.sh`, `stack.test.sh` and `init.test.sh`; one change, no spec delta, one PR — user (delegated: recommended option).
