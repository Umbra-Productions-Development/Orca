## ADDED Requirements

### Requirement: The gate's checks live in a tracked script
The project's gate checks SHALL live in `scripts/gate.sh`, tracked in the repository, and the script SHALL read nothing from `.orca/config.json`. Running `bash scripts/gate.sh` from any directory inside a checkout SHALL run every check against that checkout and exit non-zero when any check fails.

#### Scenario: A checkout without .orca
- **WHEN** `bash scripts/gate.sh` runs in a fresh clone that has no `.orca` directory
- **THEN** it runs the syntax check, the `orca.example.json` check, shellcheck when installed, the tests and gitleaks when installed, and its exit status reports whether they all passed

#### Scenario: A worktree's own version runs
- **WHEN** two worktrees share one `.orca/config.json` whose `gate` calls the script, and their branches carry different versions of `scripts/gate.sh`
- **THEN** `orca-lc gate` in each worktree runs that worktree's version

### Requirement: The gate fails on shellcheck warnings
The project gate SHALL run shellcheck at `-S warning` over `bin/orca-lc`, `install.sh`, `hooks/*.sh`, `.githooks/pre-push`, `examples/stack/*.sh` and `scripts/*.sh`, and SHALL fail when shellcheck reports any finding at warning or error severity in those files.

#### Scenario: A warning is introduced
- **WHEN** a change adds a line to `hooks/pretool.sh` that shellcheck reports as a warning
- **THEN** `orca-lc gate` exits non-zero and prints the finding

#### Scenario: Notes and style findings
- **WHEN** shellcheck reports only info or style findings in those files
- **THEN** the shellcheck step of the gate passes
