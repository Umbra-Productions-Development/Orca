## ADDED Requirements

### Requirement: envFiles and linkPaths entries are literal paths

`orca-lc worktree up` SHALL treat each `envFiles` and `linkPaths` entry as one literal path relative to the repository root: an entry holding spaces or glob characters SHALL NOT be split or expanded. `orca-lc worktree down` SHALL remove each `linkPaths` link under the same reading. An empty entry SHALL be skipped.

#### Scenario: Entry with a space

- **WHEN** `envFiles` holds `my app.env`, `linkPaths` holds `my dir/conf`, both exist in the main checkout, and `orca-lc worktree up` runs
- **THEN** the worktree holds a copy of `my app.env` and a link `my dir/conf` to the main checkout's file

#### Scenario: Entry with a glob character

- **WHEN** `envFiles` holds `*.env`, `linkPaths` holds `*.local`, the main checkout holds files literally named `*.env` and `*.local` and also `x.env` and `x.local`, and `orca-lc worktree up` runs from the main checkout
- **THEN** the worktree holds `*.env` and the `*.local` link, and neither `x.env` nor `x.local`

#### Scenario: Down removes a link with a space

- **WHEN** `worktree up` linked `my dir/conf` and `*.local`, and `orca-lc worktree down --force` runs
- **THEN** both links are removed and the copied env files are not

#### Scenario: Empty entry

- **WHEN** `envFiles` and `linkPaths` each hold an empty entry between other entries, and `orca-lc worktree up` then `orca-lc worktree down --force` run
- **THEN** the empty entries are skipped without a note, and the entries after them are copied, linked and removed as usual
