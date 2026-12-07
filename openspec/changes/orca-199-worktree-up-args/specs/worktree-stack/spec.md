## ADDED Requirements

### Requirement: Worktree commands parse flags in any position

`orca-lc worktree up` SHALL accept `--stack` in any position; its first non-flag argument SHALL be the ticket and its second the branch, counted by position, an empty argument included. `orca-lc worktree down` SHALL accept `--force` in any position, its first non-flag argument being the ticket. Either SHALL refuse, with exit status 2 and before fetching or creating anything, an argument starting with `-` that is not its own flag, and a non-flag argument past those it takes.

#### Scenario: Branch after --stack

- **WHEN** `orca-lc worktree up T-1 --stack feat/x` runs
- **THEN** the worktree is on branch `feat/x` and the stack is started

#### Scenario: Branch before --stack

- **WHEN** `orca-lc worktree up T-1 feat/x --stack` runs
- **THEN** the worktree is on branch `feat/x` and the stack is started

#### Scenario: Unknown flag

- **WHEN** `orca-lc worktree up T-1 --bogus` runs
- **THEN** it exits 2 naming `--bogus`, and no worktree or branch is created

#### Scenario: Extra argument

- **WHEN** `orca-lc worktree up T-1 br extra` runs
- **THEN** it exits 2 naming `extra`, and no worktree is created

#### Scenario: Empty ticket argument

- **WHEN** `orca-lc worktree up "" feat/x` runs
- **THEN** it fails with usage `missing <ticket>`, and no worktree or branch is created

#### Scenario: Down with a mistyped flag

- **WHEN** `orca-lc worktree down T-1 --forc` runs
- **THEN** it exits 2 naming `--forc`, and the worktree is untouched

#### Scenario: Down with --force first

- **WHEN** `orca-lc worktree down --force T-1` runs
- **THEN** it tears down the worktree of `T-1`
