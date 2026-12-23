## Why

The only CI today is `secrets.yml` (gitleaks). A shellcheck error, a failing test or a file with CRLF line endings can merge without anything noticing (#15).

## What Changes

- New `.github/workflows/ci.yml` with one job, `checks`, on `ubuntu-latest`. It runs on `pull_request` and on pushes to `main` and `stable`, the same triggers as `secrets.yml`.
- The job checks out with `actions/checkout` pinned to a commit SHA, as #170 requires of every workflow, and with full history, which two install tests read.
- The job installs shellcheck 0.11.0 from its GitHub release, with a pinned version and a sha256 check (the way `secrets.yml` installs gitleaks), and checks that it is on the PATH. It then runs `bash scripts/gate.sh`, the tracked gate script from `orca-15-shellcheck-warnings` that `orca-lc gate` also runs, so CI checks exactly what the gate checks locally and never less. A CI checkout has no `.orca/config.json`, and CI does not read it.
- `scripts/gate.sh` gains a line-ending check: it fails, and lists the files, when `git ls-files --eol` shows any tracked file as `i/crlf` or `i/mixed`.
- `secrets.yml` is unchanged. Inside `checks`, the gate's gitleaks step prints its "not installed, skipped" line, because the gitleaks job already scans.
- After merge: `checks` and `gitleaks` become required status checks on `main` and `stable`. This is a repository setting, changed by the orchestrator when the user asks; it is not in the diff.

## Impact

- New: `.github/workflows/ci.yml`.
- Changed: `scripts/gate.sh` (the line-ending check), and `tests/install-keep.test.sh`, which stubs `claude gh herdr` so it passes on a runner without them. The shared `.orca/config.json` is not touched: it already calls the script.
- No command, flag, output or config key of `orca-lc` changes.
- Depends on `orca-15-shellcheck-warnings`, which lands first in the same pull request and adds `scripts/gate.sh`, so CI starts at `-S warning`.

## Done when

- The `checks` job passes on this pull request.
- A pull request with a shellcheck warning, a failing test or a CRLF file fails `checks`.
- The time of the `checks` job on this pull request's first run is written in the PR body. If it is over 3 minutes, the speed work goes to a follow-up (design.md, Decisions).
