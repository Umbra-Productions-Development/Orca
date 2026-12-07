## Where it happens

`cmd_stack rebase`, git tool path, after the per-branch loop. The closing block computes `top`, the highest unmerged branch, forgetting each merged branch's stack config, then:

```
[ "$(pr_state "$cur")" = MERGED ] && cur="${top:-$base}"
git checkout -q "$cur"
```

With every branch merged, `top` is empty, `cur` becomes the base, and the checkout fails in a linked worktree because the main checkout holds the base branch.

## Fix

After the `top` loop, when `top` is empty (no branch of the stack is unmerged):

1. Do not check anything out; stay on `$cur` as it was when the command started (the merged branch, now out of the stack).
2. Print `stack fully merged: nothing to rebase`.
3. Print the next step on its own line:
   - in a linked worktree (`git rev-parse --git-dir` differs from `git rev-parse --git-common-dir`) at its ticket's `wt_dir`: `next: orca-lc worktree down <TICKET>`, the ticket from `ticket` uppercased, as worktree directories are named;
   - in any other linked worktree (one made by hand elsewhere, or with no ticket), where `worktree down` would answer `no worktree at …`: `next: git worktree remove <path>`, the worktree's own path;
   - in the main checkout: `next: git checkout <base>`.
4. Exit 0.

Otherwise (some branch unmerged) the code is unchanged: checkout of `$cur`, or `$top` when `$cur` merged.

Staying on the merged branch is what makes the hint work: `worktree down` without `--force` looks for a merged PR for the worktree's current branch, which this branch has. A detached HEAD would have no branch to look up and would need `--force`.

The per-branch lines (`<branch> merged; local branch kept`) still print before the new lines.

## Tests

In `tests/stack.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`), with `stackTool: git` and the gh stub:

1. **fully merged, linked worktree**: `new_repo`, `git worktree add <dir> -b abc-8/work`, in it commit, `stack add two`, commit, gate, `stack prs`, then mark both PRs `MERGED` in `$GH_STUB/prs.json`. `orca-lc stack rebase` exits 0, prints `stack fully merged` and `orca-lc worktree down ABC-8`, the current branch is still `abc-8/two`, and no `branch.abc-8/*.orcaParent` key is left.
2. **fully merged, main checkout**: the same stack in the repo itself (`abc-9/work` <- `abc-9/two`), both merged. `stack rebase` exits 0, prints `git checkout main`, stays on `abc-9/two`, and leaves no `branch.abc-9/*.orcaParent` key.
3. **fully merged, linked worktree outside `wt_dir`**: a worktree at a path with no ticket, on a branch with none, its stack merged. `stack rebase` exits 0 and prints `next: git worktree remove <path>`.

Case 1 also checks that each `<branch> merged; local branch kept` line prints before `stack fully merged`.

Case 1 must fail before the fix (exit 128) and pass after; say so in the commit body. The existing partly merged cases (bottom merged, top merged) keep passing unchanged.

## Decisions

- A fully merged stack stays on the current branch rather than checking out or detaching at `origin/<base>`, so `worktree down` finds the branch's merged PR without `--force` — user (delegated: recommended option).
- The command prints `stack fully merged: nothing to rebase` and a `next:` line, and exits 0, combining triage's suggestion and the issue's acceptance criterion — user (delegated: recommended option).
- The `next:` line names `orca-lc worktree down <TICKET>` in a linked worktree and `git checkout <base>` in the main checkout, where `worktree down` does not apply — user (delegated: recommended option). Superseded in part by the `wt_dir` decision below: a third hint, `git worktree remove <path>`, covers a linked worktree outside its ticket's `wt_dir` (PR #299 code review).
- The main checkout gets the same stay-put behaviour instead of keeping the base checkout that worked there, so one rule covers both — user (delegated: recommended option).
- A rerun after the stack dissolved keeps its `is not in a stack` exit 1; the gh-stack path is untouched — user (delegated: recommended option).
- Tests go in `tests/stack.test.sh`, one linked-worktree case and one main-checkout case — user (delegated: recommended option). Superseded in part by the `wt_dir` decision below, which adds a third case for a linked worktree outside `wt_dir` (PR #299 code review).
- The `worktree down` hint goes only to a worktree at its ticket's `wt_dir`, and any other linked worktree gets `git worktree remove <path>` instead of the literal `<ticket>` fallback, since `worktree down` cannot find such a worktree — apply, on the PR #299 code review's suggestion (user: fix every open suggestion).
- A spec delta is written for capability `stacked-prs`, though `openspec/specs` has no baseline yet (issue #62) — user (delegated: recommended option).

## Risks

- The main checkout no longer lands on the base branch after a fully merged rebase; the `next:` line says how to get there.
