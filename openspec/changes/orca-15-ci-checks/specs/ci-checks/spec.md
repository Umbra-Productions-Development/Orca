## ADDED Requirements

### Requirement: CI runs the project gate on every pull request
A GitHub Actions job named `checks` SHALL run on every pull request and on every push to `main` and `stable`, on `ubuntu-latest`. It SHALL run the gate as `bash scripts/gate.sh`, without reading `.orca/config.json`, and SHALL fail when the gate fails.

#### Scenario: A test fails
- **WHEN** a pull request makes an assert in `tests/*.test.sh` fail
- **THEN** the `checks` job fails

#### Scenario: A shellcheck finding
- **WHEN** a pull request adds a line that shellcheck reports at warning or error severity in a file the gate lints
- **THEN** the `checks` job fails

### Requirement: CI's shellcheck is pinned and present
The `checks` job SHALL install shellcheck 0.11.0 from its GitHub release, verify the download against a pinned sha256, and fail before the gate runs if shellcheck is missing or reports another version. The job SHALL use no third-party action.

#### Scenario: Checksum mismatch
- **WHEN** the downloaded shellcheck archive does not match the pinned sha256
- **THEN** the job fails before the gate runs

### Requirement: The gate rejects CRLF line endings
The project gate (`scripts/gate.sh`) SHALL fail, listing the files, when `git ls-files --eol` reports any tracked file as `i/crlf` or `i/mixed`.

#### Scenario: A CRLF file is committed
- **WHEN** a commit adds a tracked file stored with CRLF line endings
- **THEN** `orca-lc gate` exits non-zero and names the file, and so does the `checks` job

#### Scenario: A file with mixed line endings is committed
- **WHEN** a commit adds a tracked file stored with both CRLF and LF line endings
- **THEN** `orca-lc gate` exits non-zero and names the file
