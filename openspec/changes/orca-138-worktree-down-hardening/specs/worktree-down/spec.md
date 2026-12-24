## ADDED Requirements

### Requirement: Down refuses a detached HEAD

`orca-lc worktree down <ticket>` SHALL refuse, with a non-zero exit and without removing anything, when the worktree is on a detached HEAD and `--force` is not given. It SHALL NOT query pull requests with an empty branch. With `--force`, it SHALL tear down and SHALL NOT try to delete a local branch.

#### Scenario: Detached HEAD without --force

- **WHEN** the worktree is on a detached HEAD and `orca-lc worktree down <ticket>` runs
- **THEN** it exits non-zero with a message naming the detached HEAD and `--force`, and the worktree and its files are kept

#### Scenario: Detached HEAD with --force

- **WHEN** the worktree is on a detached HEAD and `orca-lc worktree down <ticket> --force` runs
- **THEN** the worktree is removed, no branch deletion is attempted, and it exits 0

### Requirement: Down stops when stackDown fails

When `stackDown` is configured and exits non-zero, `orca-lc worktree down` SHALL exit non-zero and SHALL keep the worktree, its links and its workspace, and SHALL name the command to rerun and the `--ignore-stack-failure` override. With `--ignore-stack-failure`, it SHALL tear down and print a warning naming the `stackDown` command to run by hand. `--force` alone SHALL NOT override a failed `stackDown`.

#### Scenario: stackDown fails

- **WHEN** `stackDown` exits non-zero during `orca-lc worktree down <ticket> --force`
- **THEN** it exits non-zero, does not print `torn down`, and the worktree is still in place

#### Scenario: Override

- **WHEN** `stackDown` exits non-zero during `orca-lc worktree down <ticket> --force --ignore-stack-failure`
- **THEN** it prints a warning naming the `stackDown` command, removes the worktree, and exits 0

### Requirement: Down reports a failed removal

`orca-lc worktree down` SHALL exit non-zero, SHALL NOT print `torn down`, and SHALL NOT delete the local branch when `git worktree remove` fails or the worktree directory still exists after removal. It SHALL say the worktree was kept and how to retry. When git dropped the worktree's registration while failing (a partial removal), it SHALL instead say the removal was partial, that the leftovers are in the worktree directory, and that the directory and the local branch have to be removed by hand.

#### Scenario: Locked worktree

- **WHEN** the worktree is locked and `orca-lc worktree down <ticket> --force` runs
- **THEN** it exits non-zero, prints git's reason and that the worktree is kept, and the worktree and local branch still exist

#### Scenario: Partial removal

- **WHEN** `git worktree remove --force` deletes part of the worktree, drops its registration, and exits non-zero
- **THEN** `down` exits non-zero, does not print `torn down` or `kept`, says the removal was partial with the leftovers in the worktree directory, and names removing the directory and the local branch by hand; the local branch still exists

### Requirement: Down rejects unknown arguments

`orca-lc worktree down <ticket>` SHALL accept `--force` and `--ignore-stack-failure` in any order and SHALL reject any other argument with a usage error before doing anything.

#### Scenario: Unknown flag

- **WHEN** `orca-lc worktree down <ticket> --bogus` runs
- **THEN** it exits non-zero with a usage message and the worktree is untouched
