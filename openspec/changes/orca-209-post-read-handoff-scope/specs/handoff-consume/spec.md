## ADDED Requirements

### Requirement: Only shared handoffs are consumed

`orca-lc handoff consume <file>` SHALL archive the file only when it is a direct child of `<sharedDir>/handoffs/<ticket>/`, compared as physical paths, and its front matter carries a non-empty `role:`. Any other file SHALL be left in place, and the command SHALL exit 1.

#### Scenario: Project file in a handoffs folder

- **WHEN** `orca-lc handoff consume docs/handoffs/x.md` runs in an Orca repo
- **THEN** it exits 1 and `docs/handoffs/x.md` is unchanged

#### Scenario: File without handoff front matter

- **WHEN** a file under `<sharedDir>/handoffs/<ticket>/` has no `role:` in its front matter and `handoff consume` runs on it
- **THEN** it exits 1 and the file is unchanged

#### Scenario: Real handoff

- **WHEN** `handoff consume` runs on a file `handoff write` created
- **THEN** it is stamped `consumed-by:` and moved to `archive/`

### Requirement: The post-read hook archives only real handoffs

The post-read hook SHALL archive a read file only when `handoff consume` accepts it from the session `cwd` or, failing that, from the file's own directory. Any other read SHALL leave the file untouched and print nothing. When the `cwd` attempt succeeds, `consumed-by:` SHALL carry the reading session's id.

#### Scenario: Non-Orca repo

- **WHEN** `docs/handoffs/guide.md` is read in a repo without `.orca/config.json`
- **THEN** the file is untouched and the hook prints nothing

#### Scenario: Orca repo outside sharedDir

- **WHEN** `docs/handoffs/guide.md` is read in an Orca repo
- **THEN** the file is untouched and the hook prints nothing

#### Scenario: Handoff read from another directory

- **WHEN** a live handoff is read by a session whose `cwd` is outside the handoff's repo
- **THEN** it is consumed and archived, and the hook names the archive path

#### Scenario: Reader in a linked worktree

- **WHEN** a session in a linked worktree, with `sharedDir` at the main checkout's `.orca`, reads a live handoff
- **THEN** it is consumed and archived, and its `consumed-by:` carries that session's id
