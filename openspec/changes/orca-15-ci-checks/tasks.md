Starts after `orca-15-shellcheck-warnings` is done: `scripts/gate.sh` exists and the shared config calls it.

## 1. Gate

- [x] 1.1 `scripts/gate.sh`: add the CRLF check from design.md "Gate: line endings" before the shellcheck call. `.orca/config.json` is not edited.
- [ ] 1.2 `bash scripts/gate.sh` and `orca-lc gate` pass.

## 2. Workflow

- [ ] 2.1 Add `.github/workflows/ci.yml` as in design.md "Workflow": job `checks`, pinned shellcheck 0.11.0 with a sha256 check, version check, then `bash scripts/gate.sh`.

## 3. Verify (after the orchestrator pushes, when the user asks)

- [ ] 3.1 `checks` passes on the PR. Record its time in the PR body.
- [ ] 3.2 Throwaway commits (CRLF file, shellcheck warning, failing assert) each fail `checks`; revert them, and put the run URLs in the PR body.
- [ ] 3.3 After merge, the orchestrator makes `checks` and `gitleaks` required on `main` and `stable` when the user asks.
