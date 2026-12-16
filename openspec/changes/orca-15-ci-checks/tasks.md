Starts after `orca-15-shellcheck-warnings` is done: `scripts/gate.sh` exists and the shared config calls it.

## 1. Gate

- [x] 1.1 `scripts/gate.sh`: add the CRLF check from design.md "Gate: line endings" before the shellcheck call. `.orca/config.json` is not edited.
- [x] 1.2 `bash scripts/gate.sh` and `orca-lc gate` pass.

## 2. Workflow

- [x] 2.1 Add `.github/workflows/ci.yml` as in design.md "Workflow": job `checks`, pinned shellcheck 0.11.0 with a sha256 check, version check, then `bash scripts/gate.sh`.

## 3. Fix PR #331's first CI run (design.md Context and Decisions)

Tests are paused until #347's fix (PR #350) merges: until then no `orca-lc gate`, no bare `tests/run.sh`, no `orca-lc test-affected`, and no run of `tests/install.test.sh`. Run test files by name only, as each task says.

- [ ] 3.1 Rebase `orca-15/work` onto `origin/main` (`git fetch origin` first), so the branch carries #170's `tests/workflows.test.sh` and pinned `secrets.yml`. Resolve any conflict without changing what either side means; one that needs a choice goes to the orchestrator.
- [ ] 3.2 `.github/workflows/ci.yml`: replace `uses: actions/checkout@v4` with `uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0` (the line `secrets.yml` carries), and add `with: fetch-depth: 0` under it. Check: `tests/run.sh tests/workflows.test.sh` passes.
- [ ] 3.3 `tests/install-keep.test.sh`: `orca-lc test-lock on`; after the `unset CLAUDE_CONFIG_DIR XDG_STATE_HOME` line and before the first `run`, add the stub loop of `tests/install-config-dir.test.sh` (its comment and `for t in claude gh herdr; do … done` line, writing `exit 0` stubs into `$TMPDIR/bin`); the commit body says why (PR #331's CI run: `install.sh` found no `claude`/`herdr` on the runner); `orca-lc test-lock off`. Check: `tests/run.sh tests/install-keep.test.sh tests/install-config-dir.test.sh` passes.
- [ ] 3.4 Wait for PR #350 to merge (the orchestrator says when). Then `orca-lc gate` passes on the rebased branch, and the orchestrator force-pushes it (`--force-with-lease`, since 3.1 rewrote it) when the user asks.

## 4. Verify (after the orchestrator pushes, when the user asks)

- [ ] 4.1 `checks` passes on the PR. Record its time in the PR body.
- [ ] 4.2 Throwaway commits (CRLF file, shellcheck warning, failing assert) each fail `checks`; revert them, and put the run URLs in the PR body.
- [ ] 4.3 After merge, the orchestrator makes `checks` and `gitleaks` required on `main` and `stable` when the user asks.
