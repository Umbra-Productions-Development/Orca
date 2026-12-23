## ADDED Requirements

### Requirement: Link targets are read from the link's own directory

`install.sh` SHALL resolve a symlink at an install target from the link's own directory, and SHALL compare the Orca checkout it points into with the running checkout by physical path. It SHALL compare the checkout the install manifest recorded with the running checkout by physical path as well. A dangling link at a target SHALL be treated as absent and replaced by Orca's.

#### Scenario: Dangling third-party link

- **WHEN** `~/.claude/skills/grilling` is a link to a path that does not exist and `install.sh` runs
- **THEN** it exits 0 and `~/.claude/skills/grilling` links to this checkout's `skills/grilling`

#### Scenario: Relative link into this checkout

- **WHEN** `~/.claude/skills/orca` is a relative link that resolves to this checkout's `skills/orca`, and `install.sh` runs from another directory
- **THEN** it exits 0, prints no `kept` line for that target, and leaves the link as it was

#### Scenario: Relative link into another checkout

- **WHEN** `~/.claude/skills/orca` is a relative link into another directory holding `bin/orca-lc`, and `install.sh` runs without `--force`
- **THEN** it exits 1, changes nothing, and names that checkout by its absolute physical path

#### Scenario: Relative link under a symlinked config dir

- **WHEN** `~/.claude` is a link to a physical directory, `~/.claude/skills/orca` is a relative link whose `..` reaches this checkout when taken from that physical directory and a different directory holding `bin/orca-lc` when taken as text from `~/.claude/skills`, and `install.sh` runs
- **THEN** it exits 0, prints no `kept` line for that target, and leaves the link as it was

#### Scenario: Rerun through another spelling of this checkout

- **WHEN** Orca was installed through a symlinked path to this checkout, and `install.sh` reruns through the checkout's real path (or the reverse)
- **THEN** it exits 0, reports no target as belonging to another Orca checkout, and leaves the links as they were

#### Scenario: Link text with a trailing slash

- **WHEN** `~/.claude/skills/orca` is a link into this checkout's `skills/orca` whose text ends in `/`, and `install.sh` runs
- **THEN** it exits 0, prints no `kept` line for that target, and leaves the link as it was

#### Scenario: Uninstall removes a relative link into this checkout

- **WHEN** `~/.claude/skills/orca` is a relative link into this checkout's `skills/orca`, install has run over it, and `install.sh --uninstall` runs
- **THEN** it exits 0, `~/.claude/skills/orca` no longer exists, and this checkout's `skills/orca` is intact
