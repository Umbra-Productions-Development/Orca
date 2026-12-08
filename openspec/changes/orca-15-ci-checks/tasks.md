Starts after `orca-15-shellcheck-warnings` is done.

## 1. Gate

- [ ] 1.1 `.orca/config.json` `gate`: add the CRLF check from design.md "Gate: line endings" before the shellcheck call.
- [ ] 1.2 `orca-lc gate` passes.

## 2. Workflow

- [ ] 2.1 Add `.github/workflows/ci.yml` as in design.md "Workflow": job `checks`, pinned shellcheck 0.11.0 with a sha256 check, version check, then the gate read from `.orca/config.json`.

## 3. Verify (after the orchestrator pushes, when the user asks)

- [ ] 3.1 `checks` passes on the PR. Record its time in the PR body.
- [ ] 3.2 Throwaway commits (CRLF file, shellcheck warning, failing assert) each fail `checks`; revert them, and put the run URLs in the PR body.
- [ ] 3.3 After merge, the orchestrator makes `checks` and `gitleaks` required on `main` and `stable` when the user asks.
