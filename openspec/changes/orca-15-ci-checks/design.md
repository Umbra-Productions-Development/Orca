# Design: CI runs the gate on every pull request

## Context

Established facts (main at the time of proposal):

- `.github/workflows/secrets.yml` is the only workflow: gitleaks 8.30.1, downloaded and checked with `sha256sum -c`, on `pull_request` and pushes to `main`/`stable`, `permissions: contents: read`.
- Branch protection on `main` requires one review and code-owner review, and **no status checks**, not even `gitleaks`.
- The gate (`scripts/gate.sh` from `orca-15-shellcheck-warnings`; the shared `.orca/config.json` `gate` calls it) runs `bash -n` on the shell files, `jq empty orca.example.json`, shellcheck if installed, `tests/run.sh`, and gitleaks if installed. A missing shellcheck prints `gate: shellcheck not installed, skipped`, so on its own the gate cannot tell CI that shellcheck didn't run.
- `tests/lib.sh` itself needs only bash, git and jq, all on `ubuntu-latest`, and sets `HERDR_ENV=0` and the global git config to `/dev/null`. Some tests need more, which PR #331's first CI run (run 48175424423, 28/30 test files passed) showed:
  - `install.sh` refuses to run without `claude git jq gh herdr` on the PATH ("missing required tool"). `ubuntu-latest` has no `claude` and no `herdr`. `tests/install-config-dir.test.sh` puts `exit 0` stubs for `claude gh herdr` in lib.sh's `$TMPDIR/bin`, and `tests/install.test.sh` runs `install.sh` with a stub-only PATH. `tests/install-keep.test.sh` stubs nothing, so every one of its cases expecting exit 0 failed in CI; locally it calls the real `claude` (`claude plugin list`).
  - Two tests read git history: `tests/install-keep.test.sh` takes `skills/orca/SKILL.md` from a fixed older commit on main, and `tests/install.test.sh`'s `t_stale_copy` walks the file's log for an older version. `actions/checkout` fetches depth 1 by default, so both failed.
- #170 (PR #284, merged after this branch was cut) pins `actions/checkout` in `secrets.yml` to `11d5960a326750d5838078e36cf38b85af677262 # v4.4.0` and adds `tests/workflows.test.sh`, which fails the gate on any `uses:` in `.github/workflows` that is not a 40-hex commit SHA with a `# vX.Y.Z` comment.
- No tracked file is CRLF today (`git ls-files --eol`), and `.gitattributes` sets `* text=auto eol=lf`.
- shellcheck 0.11.0 is what the maintainers run locally. Ubuntu's package is older and reports a different set of findings. The release asset `shellcheck-v0.11.0.linux.x86_64.tar.xz` from `github.com/koalaman/shellcheck` has sha256 `8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198` (downloaded and hashed during propose) and unpacks to `shellcheck-v0.11.0/shellcheck`.
- Test time: a local run of the whole suite took 7m18s, but the machine was busy (load average around 6 on 4 cores). `tests/install.test.sh` alone took 405s on a machine with a load average around 10. The next slowest were `role-sessions` (56s), `handoff` (35s), and `hook-push` and `leak-check` (about 20s each). The time on an idle GitHub runner is unknown until the first run.

## Workflow

`.github/workflows/ci.yml`:

- `name: ci`; `on: pull_request` and `push: branches: [main, stable]`; `permissions: contents: read`.
- Job `checks`, `runs-on: ubuntu-latest`, env `SHELLCHECK_VERSION: 0.11.0` and `SHELLCHECK_SHA256` (value above).
- Steps:
  1. `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0`, the pin `secrets.yml` carries since #170, with `fetch-depth: 0` (full history, as `secrets.yml` also fetches), because two tests read older commits.
  2. Install shellcheck: download the release asset, `sha256sum -c`, extract, put its directory first on `$GITHUB_PATH`.
  3. `shellcheck --version` and check that the version line says `0.11.0`. This is what stops the gate's "not installed, skipped" path from passing CI silently.
  4. Run the gate: `bash scripts/gate.sh`. `.orca` is gitignored, so a CI checkout has no `.orca/config.json`; the script needs none.
- Only GitHub-owned actions (`actions/checkout`) are used; everything else is downloaded with a pinned version and a checksum.

## Gate: line endings

Add to `scripts/gate.sh`, after `jq empty orca.example.json` and before shellcheck:

```
crlf=$(git ls-files --eol | awk '$1 == "i/crlf" || $1 == "i/mixed"'); if [ -n "$crlf" ]; then echo "gate: CRLF line endings in the index:"; echo "$crlf"; exit 1; fi
```

The script runs under `set -e`, and `set -e` ignores a `!`-negated pipeline, so `! git ls-files --eol | grep -q i/crlf` would never stop the gate. The explicit `if … exit 1` does. The index column (`i/`) is the one checked, because that is what is committed; the working-tree column depends on the cloning OS. `i/mixed` (a file committed with both CRLF and LF endings) is matched too, since it also carries CRLF lines (PR #331 review, Suggestion on `scripts/gate.sh`).

## Tests

No new test files. One test file changes: `tests/install-keep.test.sh` puts `exit 0` stubs for `claude gh herdr` in lib.sh's `$TMPDIR/bin` before its first `install.sh` run, the same two lines as `tests/install-config-dir.test.sh`, so it passes on a runner without those tools and never calls the real ones. `tests/workflows.test.sh` (from #170) checks the `ci.yml` pin.

`scripts/gate.sh` is the gate itself, run by every `orca-lc gate` and by the CI job. Proof that it works:

- a failing assert in a test → `checks` fails: PR #331's first CI run, run 48175424423 (Context);
- a file with CRLF endings, a shellcheck warning, and a syntax error → `scripts/gate.sh` exits 1 and names the file: Excalimbito's scratch-clone run in the PR #331 review (`Checked`, `scripts/gate.sh`), cited by that review, not by a commit;
- the passing run, 49697906867, took 4m39s.

The PR body records the 4m39s time and the URLs of runs 48175424423 and 49697906867. No throwaway commits are pushed for the CRLF and shellcheck cases.

## Decisions

- CI runs the gate, after installing a pinned shellcheck and checking that it is on the PATH, instead of separate steps that copy the gate — user (recommended, accepted).
- CI runs `bash scripts/gate.sh`, the tracked script the shared config's `gate` also calls, not a command read from `.orca/config.json`, which is gitignored and absent on a CI checkout — user (2026-12-08, via the orchestrator; supersedes reading the gate from `.orca/config.json`).
- A new `ci.yml` with one job, `checks`, on `pull_request` and pushes to `main`/`stable`; `secrets.yml` stays as it is — user (recommended, accepted).
- shellcheck 0.11.0 from the koalaman GitHub release, pinned with a sha256 — user (recommended, accepted).
- The CRLF check is a line in the gate, so it runs locally and in CI — user (recommended, accepted). It goes in `scripts/gate.sh`, following the decision above — propose.
- After merge, `checks` and `gitleaks` become required status checks on `main` and `stable`, as a manual repository-settings step the orchestrator does only when the user asks — user (recommended, accepted).
- CI ships now and the first run's time is measured. If it is over 3 minutes, a parallel `tests/run.sh` and a split of `tests/install.test.sh` go to a follow-up — user (recommended, accepted).
- The gate's threshold moves to `-S warning` in the sibling change `orca-15-shellcheck-warnings`, which lands first — user.
- `tests/install-keep.test.sh` stubs `claude gh herdr` itself, as `tests/install-config-dir.test.sh` does, instead of `ci.yml` putting stubs on the runner's PATH or `tests/lib.sh` stubbing them for every test (#165 wants lib.sh's stubs to fail) — user (2026-12-15, recommended, accepted; after PR #331's first CI run).
- `ci.yml` checks out with `fetch-depth: 0` instead of rewriting the two history-reading tests — user (2026-12-15, recommended, accepted; after PR #331's first CI run).
- `ci.yml` pins `actions/checkout` to the commit SHA and `# v4.4.0` comment `secrets.yml` uses, following #170 (PR #284); the branch is rebased onto main first so `tests/workflows.test.sh` checks it — propose (follows #170, no choice left).
- The CRLF and shellcheck cases are not proven by CI runs on throwaway commits; the failing-test case is shown by run 48175424423, the CRLF and shellcheck cases by the scratch-clone run in the PR #331 review — user (2026-12-23, via the orchestrator; answers the review's Should fix on task 4.2, supersedes pushing throwaway commits).
- The CRLF check matches `i/mixed` as well as `i/crlf` — propose (2026-12-23; takes the PR #331 review's Suggestion: a mixed file carries CRLF lines, which is what the check exists to catch, and the cost is one awk clause).
- `tests/install-keep.test.sh` keeps its own `claude gh herdr` stub loop after the rebase onto main: main's `tests/lib.sh` stubs only `codegraph` and `codebase-memory-mcp`, so the earlier decision stands — propose (2026-12-23, checked against main at 40928c1).

## Risks

- `checks` may take over 3 minutes because of `tests/install.test.sh`. That is accepted (Decisions) and measured on the first run.
- A test that depends on the host can pass locally and fail on the runner, or the other way round. PR #331's first run showed two (Context); others may appear once those pass. On a maintainer's host, `hook-session-start.test.sh` already fails inside herdr because `HERDR_*` variables leak in from the host (follow-up).
- If the shellcheck release asset is replaced upstream, the checksum stops matching and CI fails closed. That is the point of the checksum.
