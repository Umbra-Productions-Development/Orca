## ADDED Requirements

### Requirement: Tests start from a clean session environment

`tests/lib.sh` SHALL unset every exported `ORCA_*` variable except those named `ORCA_TEST_*`, the suite's own, and every exported `HERDR_*` variable, before any test runs, then set `HERDR_ENV=0`. The suite SHALL give the same result whatever session variables the caller exports.

#### Scenario: Run from a ticket tab

- **WHEN** `tests/run.sh` runs with `ORCA_TICKET`, `ORCA_ROLE` and `HERDR_*` variables exported, as a ticket tab, orchestrator session or subagent has them
- **THEN** it gives the same result as with none of them exported

#### Scenario: A variable no list names

- **WHEN** an `ORCA_*` variable no test or script knows, such as `ORCA_FOO`, is exported by the caller
- **THEN** it is unset once `tests/lib.sh` is sourced

#### Scenario: The suite's own variables survive

- **WHEN** `tests/run.sh` sources `tests/lib.sh` for a test file, with `ORCA_TEST_TMP` and another `ORCA_TEST_*` variable (such as `ORCA_TEST_JOBS`) exported
- **THEN** `ORCA_TEST_TMP` still names that file's temp dir and the other `ORCA_TEST_*` variable keeps its value
