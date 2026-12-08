## ADDED Requirements

### Requirement: The gate fails on shellcheck warnings
The project gate SHALL run shellcheck at `-S warning` over `bin/orca-lc`, `install.sh`, `hooks/*.sh`, `.githooks/pre-push` and `examples/stack/*.sh`, and SHALL fail when shellcheck reports any finding at warning or error severity in those files.

#### Scenario: A warning is introduced
- **WHEN** a change adds a line to `hooks/pretool.sh` that shellcheck reports as a warning
- **THEN** `orca-lc gate` exits non-zero and prints the finding

#### Scenario: Notes and style findings
- **WHEN** shellcheck reports only info or style findings in those files
- **THEN** the shellcheck step of the gate passes
