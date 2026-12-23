Starts after `orca-15-shellcheck-warnings` is done: `scripts/gate.sh` exists and the shared config calls it.

## 1. Gate

- [x] 1.1 `scripts/gate.sh`: add the CRLF check from design.md "Gate: line endings" before the shellcheck call. `.orca/config.json` is not edited.
- [x] 1.2 `bash scripts/gate.sh` and `orca-lc gate` pass.

## 2. Workflow

- [x] 2.1 Add `.github/workflows/ci.yml` as in design.md "Workflow": job `checks`, pinned shellcheck 0.11.0 with a sha256 check, version check, then `bash scripts/gate.sh`.

## 3. Fix PR #331's first CI run (design.md Context and Decisions)

Tests are paused until #347's fix (PR #350) merges: until then no `orca-lc gate`, no bare `tests/run.sh`, no `orca-lc test-affected`, and no run of `tests/install.test.sh`. Run test files by name only, as each task says.

- [x] 3.1 Rebase `orca-15/work` onto `origin/main` (`git fetch origin` first), so the branch carries #170's `tests/workflows.test.sh` and pinned `secrets.yml`. Resolve any conflict without changing what either side means; one that needs a choice goes to the orchestrator.
- [x] 3.2 `.github/workflows/ci.yml`: replace `uses: actions/checkout@v4` with `uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0` (the line `secrets.yml` carries), and add `with: fetch-depth: 0` under it. Check: `tests/run.sh tests/workflows.test.sh` passes.
- [x] 3.3 `tests/install-keep.test.sh`: `orca-lc test-lock on`; after the `unset CLAUDE_CONFIG_DIR XDG_STATE_HOME` line and before the first `run`, add the stub loop of `tests/install-config-dir.test.sh` (its comment and `for t in claude gh herdr; do … done` line, writing `exit 0` stubs into `$TMPDIR/bin`); the commit body says why (PR #331's CI run: `install.sh` found no `claude`/`herdr` on the runner); `orca-lc test-lock off`. Check: `tests/run.sh tests/install-keep.test.sh tests/install-config-dir.test.sh` passes.
- [x] 3.4 Wait for PR #350 to merge. Done: #350 merged on `main` (9376166), followed by #360 and #329; section 5 rebases onto it and runs the gate. The pause on tests above ends with it.

## 4. Verify (after the orchestrator pushes, when the user asks)

- [ ] 4.1 `checks` passes on the PR. Record in the PR body the 4m39s time of run 49697906867 and the URLs of runs 48175424423 and 49697906867 (`https://github.com/Umbra-Productions-Development/Orca/actions/runs/<id>`); after 5.3's push, add the new run's time and URL too.
- [ ] 4.2 No throwaway commits (design.md "Tests", Decisions). The PR body says: the failing-test case is run 48175424423; the CRLF and shellcheck cases are shown by the scratch-clone run of `scripts/gate.sh` in Excalimbito's PR #331 review, linked by review URL (`https://github.com/Umbra-Productions-Development/Orca/pull/331#pullrequestreview-6480071352`), not by a commit.
- [ ] 4.3 After merge, the orchestrator makes `checks` and `gitleaks` required on `main` and `stable` when the user asks.

## 5. PR #331 review (2026-12-23)

- [x] 5.1 Rebase `orca-15/work` onto the current `origin/main` (`git fetch origin` first; 40928c1 or later, carrying #350, #360 and #329). The only file both sides change is `tests/install-keep.test.sh`: resolve with `orca-lc test-lock on`, take main's version (its one-line guard, `[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { … }`, and main's lines otherwise), then re-add this branch's comment and `for t in claude gh herdr; do … done` stub loop after the `src="$ORCA_SRC"; tmp="$TMPDIR"; unset …` line, unchanged; `orca-lc test-lock off`. Keep #350's temp-safety rules: the guard line exact, and any new temp dir only through `temp_dir` (the stub loop makes none; it writes into lib.sh's `$TMPDIR/bin`). The stub loop is still needed: main's `tests/lib.sh` stubs only `codegraph` and `codebase-memory-mcp` (design.md Decisions). `.github/workflows/ci.yml` keeps `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0` (#170/#284). Any other conflict that needs a choice goes to the orchestrator. Check: `tests/run.sh tests/install-keep.test.sh tests/install-config-dir.test.sh tests/temp-safety.test.sh tests/workflows.test.sh` passes.
- [x] 5.2 `scripts/gate.sh`: the CRLF line's awk pattern becomes `$1 == "i/crlf" || $1 == "i/mixed"`, as design.md "Gate: line endings" shows; nothing else on the line changes. Check: in a scratch clone (not this worktree), a file committed with mixed endings makes `bash scripts/gate.sh` exit 1 and name it.
- [ ] 5.3 `orca-lc gate` passes on the rebased branch. The orchestrator force-pushes it with `--force-with-lease` (the user authorized it on 2026-12-23), then 4.1 adds the new run.
