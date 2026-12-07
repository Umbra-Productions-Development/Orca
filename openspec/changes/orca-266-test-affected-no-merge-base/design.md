## Context

`pick_base` (ORCA-69) picks the base for `evidence` and `test-affected`: `origin/<baseBranch>` after a fetch, else the local `<baseBranch>`, else `HEAD~1` labelled `no base`. Each command then computes its own merge base:

- `cmd_evidence`: `mb=$(git merge-base HEAD "$base" 2>/dev/null) || die "no merge base between HEAD and $base"`, before the redirect that writes the evidence file, so a failure leaves the last good file in place.
- `cmd_test_affected`: `mb=$(git merge-base HEAD "$base" 2>/dev/null) || mb=$(git rev-parse HEAD~1)`, silently.

No other `orca-lc` command has this fallback. `worktree up` dies on `no base` and never computes a merge base; the stack code (`orcaParentTip`, `rebase`) handles an empty merge base explicitly.

## Merge base helper

A new helper in `bin/orca-lc`, next to `pick_base`:

```
# merge_base_or_die <base> -> the merge base of HEAD and <base>; dies naming <base> when there is none.
# Called as mb=$(merge_base_or_die ...): die only ends that subshell, so every caller adds || exit 1.
merge_base_or_die() { git merge-base HEAD "$1" 2>/dev/null || die "no merge base between HEAD and $1"; }
```

Both commands call it as `mb=$(merge_base_or_die "$base") || exit 1`. `die` runs inside the command substitution, so its message reaches stderr from the subshell and the caller exits on the status. `cmd_evidence` keeps the call before the redirect, so a failure still leaves the evidence file untouched (`tests/base.test.sh` case 6).

`cmd_test_affected` dies before computing the file list, so the test command never runs.

## Unchanged

- `pick_base` returning 1 with `HEAD~1` (`no base`): when HEAD has a parent, `merge-base HEAD HEAD~1` succeeds, so `test-affected` and `evidence` still go on with `HEAD~1`, as `tests/base.test.sh` case 14 asserts. When HEAD is a root commit (a one-commit repo with no base branch), `HEAD~1` does not exist, so `merge_base_or_die` now exits 1 with `no merge base between HEAD and HEAD~1`, where before the command went on with a broken diff. Issue #219 owns that path, the root-commit case included.
- No automatic `git fetch --deepen` or `--unshallow` for a shallow clone: the message names the base, and deepening is the caller's call.

## Tests

`tests/base.test.sh`, a test edit (`orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`):

15. **test-affected, no merge base**: `new_repo '{"project":"proj","gate":"true","baseBranch":"orphan","testCommand":"echo TESTED"}'`, then `git remote remove origin`, an orphan branch `orphan` with one commit, and back on `main` one more commit. `orca-lc test-affected` exits 1, its output contains `no merge base between HEAD and orphan`, and does not contain `TESTED`. The `codegraph` stub the file already installs stays in place, so without the fix the test command would run.

Case 15 must fail before the fix (today it exits 0 and prints `TESTED`) and pass after; cases 6 and 14 pass before and after.

Case 6 (evidence, no merge base) now asserts the full message, `no merge base between HEAD and orphan`, where it matched only `orphan`, so the `base-selection` spec's message is pinned for `evidence` as case 15 pins it for `test-affected`. A test edit under the test lock, from a suggestion in the ORCA-266 code review; it passes before and after the fix.

## Decisions

- Scope is the no-merge-base fallback only; `pick_base`'s `no base` → `HEAD~1` path stays for issue #219 — decided by: user (delegated: recommended option).
- `test-affected` dies with exactly `evidence`'s message, `no merge base between HEAD and <base>`, exit 1, as issue #266's Expected section asks — decided by: user (delegated: recommended option).
- One helper, `merge_base_or_die`, serves both commands so the check and message cannot drift — decided by: user (delegated: recommended option).
- No automatic deepening of a shallow clone — decided by: user (delegated: recommended option).
- One new `tests/base.test.sh` case using an orphan base; no shallow-clone fixture, since both reach the same failed `git merge-base` — decided by: user (delegated: recommended option).
- A spec delta under a new `base-selection` capability carries the requirement — decided by: user (delegated: recommended option).
- `docs/daily-use.md` gains one sentence on the no-merge-base exit — decided by: user (delegated: recommended option).
- ORCA-69's `design.md` decision that "`test-affected`'s own `HEAD~1` fallback for a base with no merge base stays" (from the PR #149 code review) is reversed here and left as written there, as its record — decided by: user (delegated: recommended option).

## Risks

- A CI job that ran `test-affected` in a shallow clone and passed now fails. That pass tested the wrong set; the failure names the base, and the fix is a deeper fetch.
