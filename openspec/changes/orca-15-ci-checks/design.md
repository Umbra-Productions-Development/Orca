# Design: CI runs the gate on every pull request

## Context

Established facts (main at the time of proposal):

- `.github/workflows/secrets.yml` is the only workflow: gitleaks 8.30.1, downloaded and checked with `sha256sum -c`, on `pull_request` and pushes to `main`/`stable`, `permissions: contents: read`.
- Branch protection on `main` requires one review and code-owner review, and **no status checks**, not even `gitleaks`.
- The gate (`scripts/gate.sh` from `orca-15-shellcheck-warnings`; the shared `.orca/config.json` `gate` calls it) runs `bash -n` on the shell files, `jq empty orca.example.json`, shellcheck if installed, `tests/run.sh`, and gitleaks if installed. A missing shellcheck prints `gate: shellcheck not installed, skipped`, so on its own the gate cannot tell CI that shellcheck didn't run.
- The tests need only bash, git and jq (`tests/lib.sh`), all on `ubuntu-latest`. `tests/lib.sh` sets `HERDR_ENV=0` and the global git config to `/dev/null`.
- No tracked file is CRLF today (`git ls-files --eol`), and `.gitattributes` sets `* text=auto eol=lf`.
- shellcheck 0.11.0 is what the maintainers run locally. Ubuntu's package is older and reports a different set of findings. The release asset `shellcheck-v0.11.0.linux.x86_64.tar.xz` from `github.com/koalaman/shellcheck` has sha256 `8c3be12b05d5c177a04c29e3c78ce89ac86f1595681cab149b65b97c4e227198` (downloaded and hashed during propose) and unpacks to `shellcheck-v0.11.0/shellcheck`.
- Test time: a local run of the whole suite took 7m18s, but the machine was busy (load average around 6 on 4 cores). `tests/install.test.sh` alone took 405s on a machine with a load average around 10. The next slowest were `role-sessions` (56s), `handoff` (35s), and `hook-push` and `leak-check` (about 20s each). The time on an idle GitHub runner is unknown until the first run.

## Workflow

`.github/workflows/ci.yml`:

- `name: ci`; `on: pull_request` and `push: branches: [main, stable]`; `permissions: contents: read`.
- Job `checks`, `runs-on: ubuntu-latest`, env `SHELLCHECK_VERSION: 0.11.0` and `SHELLCHECK_SHA256` (value above).
- Steps:
  1. `actions/checkout@v4` (the same action and version as `secrets.yml`; default depth).
  2. Install shellcheck: download the release asset, `sha256sum -c`, extract, put its directory first on `$GITHUB_PATH`.
  3. `shellcheck --version` and check that the version line says `0.11.0`. This is what stops the gate's "not installed, skipped" path from passing CI silently.
  4. Run the gate: `bash scripts/gate.sh`. `.orca` is gitignored, so a CI checkout has no `.orca/config.json`; the script needs none.
- Only GitHub-owned actions (`actions/checkout`) are used; everything else is downloaded with a pinned version and a checksum.

## Gate: line endings

Add to `scripts/gate.sh`, after `jq empty orca.example.json` and before shellcheck:

```
crlf=$(git ls-files --eol | awk '$1 == "i/crlf"'); if [ -n "$crlf" ]; then echo "gate: CRLF line endings in the index:"; echo "$crlf"; exit 1; fi
```

The script runs under `set -e`, and `set -e` ignores a `!`-negated pipeline, so `! git ls-files --eol | grep -q i/crlf` would never stop the gate. The explicit `if … exit 1` does. The index column (`i/`) is the one checked, because that is what is committed; the working-tree column depends on the cloning OS.

## Tests

No new test files. `scripts/gate.sh` is the gate itself, run by every `orca-lc gate` and by the CI job. Proof that it works goes in the PR, by pushing throwaway commits to the PR branch and reverting them before review:

- a file with CRLF endings → `checks` fails on the line-ending step;
- a shellcheck warning in `hooks/` → `checks` fails;
- a failing assert in a test → `checks` fails.

Each run's URL goes in the PR body.

## Decisions

- CI runs the gate, after installing a pinned shellcheck and checking that it is on the PATH, instead of separate steps that copy the gate — user (recommended, accepted).
- CI runs `bash scripts/gate.sh`, the tracked script the shared config's `gate` also calls, not a command read from `.orca/config.json`, which is gitignored and absent on a CI checkout — user (2026-12-08, via the orchestrator; supersedes reading the gate from `.orca/config.json`).
- A new `ci.yml` with one job, `checks`, on `pull_request` and pushes to `main`/`stable`; `secrets.yml` stays as it is — user (recommended, accepted).
- shellcheck 0.11.0 from the koalaman GitHub release, pinned with a sha256 — user (recommended, accepted).
- The CRLF check is a line in the gate, so it runs locally and in CI — user (recommended, accepted). It goes in `scripts/gate.sh`, following the decision above — propose.
- After merge, `checks` and `gitleaks` become required status checks on `main` and `stable`, as a manual repository-settings step the orchestrator does only when the user asks — user (recommended, accepted).
- CI ships now and the first run's time is measured. If it is over 3 minutes, a parallel `tests/run.sh` and a split of `tests/install.test.sh` go to a follow-up — user (recommended, accepted).
- The gate's threshold moves to `-S warning` in the sibling change `orca-15-shellcheck-warnings`, which lands first — user.

## Risks

- `checks` may take over 3 minutes because of `tests/install.test.sh`. That is accepted (Decisions) and measured on the first run.
- A test that depends on the host can pass locally and fail on the runner, or the other way round. The first run shows this. On a maintainer's host, `hook-session-start.test.sh` already fails inside herdr because `HERDR_*` variables leak in from the host (follow-up).
- If the shellcheck release asset is replaced upstream, the checksum stops matching and CI fails closed. That is the point of the checksum.
