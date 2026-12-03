## ADDED Requirements

### Requirement: A base with no merge base stops test-affected and evidence
When the base `orca-lc test-affected` or `orca-lc evidence` uses resolves but shares no merge base with `HEAD`, the command SHALL exit 1 with `no merge base between HEAD and <base>` and SHALL NOT fall back to another commit.

#### Scenario: test-affected against an unrelated base
- **WHEN** `baseBranch` names a branch with no history in common with `HEAD` and `orca-lc test-affected` runs
- **THEN** it exits 1, prints `no merge base between HEAD and <base>`, and does not run `testCommand`

#### Scenario: evidence against an unrelated base
- **WHEN** `orca-lc evidence <base>` runs with a base that shares no history with `HEAD`
- **THEN** it exits 1, prints `no merge base between HEAD and <base>`, and leaves the last evidence file unchanged
