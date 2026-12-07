## Why

`orca-lc stack rebase` exits 128 when every branch in the stack has merged (issue #191). After the loop, with no unmerged branch left, `cur="${top:-$base}"` falls back to the base branch and the command runs `git checkout -q <base>`. In a linked worktree, the usual home of a ticket's stack (`orca-lc worktree up`), the main checkout already holds the base branch, so git refuses (`fatal: '<base>' is already used by worktree at …`) and the command fails, though the rebase itself did everything it had to: each merged branch was reported and its stack config was dropped. Reproduced on main at the head this change is based on: two-branch stack in a linked worktree, both PRs marked merged in the gh stub, exit 128, still on the merged top branch.

## What Changes

- When no branch of the stack is left unmerged, `stack rebase` checks nothing out: it stays on the current branch, prints `stack fully merged: nothing to rebase`, then the next step, and exits 0.
- The next step is `orca-lc worktree down <TICKET>` in a linked worktree at its ticket's `wt_dir`, `git worktree remove <path>` in any other linked worktree, and `git checkout <base>` in the main checkout.
- A partly merged stack is unchanged: the command still ends on the current branch, or on the top unmerged branch when the current one merged.
- New cases in `tests/stack.test.sh`, one per hint; one sentence in `docs/daily-use.md`.

## Impact

- Code: `bin/orca-lc` (`cmd_stack`, `rebase`, the closing checkout). Tests: `tests/stack.test.sh`. Docs: `docs/daily-use.md`. Spec: `stacked-prs` gains one requirement.
- Behaviour: a fully merged stack ends with exit 0 and a pointer to the next command, on the branch it was on. In the main checkout this replaces the old checkout of the base branch, which worked there.
- Out of scope: the `gh-stack` tool path (`gh stack rebase` owns it); a rerun after the stack dissolved, which still says `<branch> is not in a stack` and exits 1; deleting the merged local branches, which `worktree down` does for the branch it is on.
