## Why

Issue #88: during ORCA-8, `orca-lc evidence origin/main` built its evidence against a local `main` that was behind `origin/main`, so the file listed changes that were not in the branch. Its "Done when" asks that `orca-lc evidence <base>` report only the commits in `<base>..HEAD` in every section, with a test where the local base branch differs from `<base>`.

ORCA-69 (#149) has since fixed the cause: `cmd_evidence` computes `git merge-base HEAD "$base"` once and passes that sha to `detect_changes`, the `codegraph affected` diff and the `--stat` diff, with the base and merge base named in the file's header. Rebuilt during exploration (local `main` at the seed, `origin/main` one commit ahead, a branch cut from `origin/main`), the merge base is `origin/main` and only the branch's own file appears; the current `detect_changes` resolves `origin/main` correctly even when given the ref name. What #88 still lacks is its test: `tests/base.test.sh` covers the default base (case 1) and an explicit stale `main` (case 3), but never an explicit remote base while the local base branch is behind it.

## What Changes

- `tests/base.test.sh` gets case 15, "evidence, explicit remote base, stale local main": `orca-lc evidence origin/main` on the stale fixture reports only the branch's own commits in every section.
- No code change: the test passes on main as #149 left it, which the commit body states.

## Impact

- Tests: `tests/base.test.sh` (a test edit, under `orca-lc test-lock`).
- Code, docs, config, help: unchanged. `docs/daily-use.md` already says `evidence <base>` uses the base as given and names it in the header.
- Out of scope: refusing an ambiguous base (for example a local branch named `origin/main` shadowing the remote-tracking ref); nobody has hit it.
