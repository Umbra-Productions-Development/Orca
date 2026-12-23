## ADDED Requirements

### Requirement: Rebasing a fully merged stack ends cleanly

When every branch of the stack has merged, `orca-lc stack rebase` (git tool) SHALL leave the current branch checked out, print `stack fully merged: nothing to rebase` and the next step, and exit 0. The next step SHALL be `orca-lc worktree down <TICKET>` in a linked worktree at its ticket's worktree directory, `git worktree remove <path>` in any other linked worktree, and `git checkout <base>` in the main checkout.

#### Scenario: Fully merged stack in a linked worktree

- **WHEN** both branches of a two-branch stack in a linked worktree have merged PRs and `orca-lc stack rebase` runs
- **THEN** it exits 0, prints `orca-lc worktree down <TICKET>`, and the worktree stays on the branch it was on

#### Scenario: Fully merged stack in a linked worktree made by hand

- **WHEN** every branch of a stack in a linked worktree outside its ticket's worktree directory has a merged PR and `orca-lc stack rebase` runs
- **THEN** it exits 0 and prints `git worktree remove <path>` with the worktree's path

#### Scenario: Fully merged stack in the main checkout

- **WHEN** every branch of a stack in the main checkout has a merged PR and `orca-lc stack rebase` runs
- **THEN** it exits 0, prints `git checkout <base>`, and the checkout stays on the branch it was on

#### Scenario: Partly merged stack

- **WHEN** the bottom branch has merged and the one above it has not
- **THEN** `stack rebase` moves the unmerged branch onto the base and ends on the branch it started on, or on the top unmerged branch when the starting branch merged, as before
