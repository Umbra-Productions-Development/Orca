## ADDED Requirements

### Requirement: Sessions are found when the repository path contains a space

`orca-lc peers` SHALL list, and `orca-lc notify` SHALL reach, the herdr sessions whose working directory is the main checkout or any worktree of the repository, when that path contains one or more spaces, exactly as for a path without spaces.

#### Scenario: Peers lists sessions under a spaced path

- **WHEN** the main checkout is at `.../my projects/main`, a worktree is at `.../my projects/ABC-1`, and a herdr session runs in each
- **THEN** `orca-lc peers` lists both sessions

#### Scenario: Notify by name reaches a session under a spaced path

- **WHEN** a session `abc1-propose` runs in the worktree `.../my projects/ABC-1`
- **AND** `orca-lc notify abc1-propose "<text>"` runs
- **THEN** the prompt is sent to `abc1-propose` and the command prints `sent to`

#### Scenario: Notify by ticket and role reaches a session under a spaced path

- **WHEN** a session `abc1-propose` runs in the worktree `.../my projects/ABC-1`
- **AND** `orca-lc notify ABC-1 --role propose "<text>"` runs
- **THEN** the prompt is sent to `abc1-propose`
