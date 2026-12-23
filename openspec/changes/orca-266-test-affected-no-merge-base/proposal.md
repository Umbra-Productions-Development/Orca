## Why

`orca-lc test-affected` falls back to `HEAD~1` when its base resolves but `git merge-base HEAD <base>` finds nothing (`bin/orca-lc`, `cmd_test_affected`: `mb=$(git merge-base HEAD "$base" 2>/dev/null) || mb=$(git rev-parse HEAD~1)`). It then tests only the last commit's files and exits 0, with no word that the test set is wrong (issue #266). This happens in a shallow clone whose history does not reach the fork point (CI, `--depth`) and with unrelated histories. `orca-lc evidence` already dies in the same case with `no merge base between HEAD and <base>`, so the two commands disagree.

Reproduced on main at the time of this proposal: a repo with `baseBranch` set to an orphan branch and two commits on `main` ran `test-affected`, tested only the second commit's file, and exited 0; `evidence` in the same repo exited 1 with `no merge base between HEAD and other`.

## What Changes

- `test-affected` dies with `no merge base between HEAD and <base>`, exit 1, before running the test command, when its base resolves and shares no merge base with `HEAD`. The message is the one `evidence` prints.
- `evidence` and `test-affected` take their merge base from one helper, so the check and the message cannot drift apart.
- `pick_base`'s own `HEAD~1` fallback when no base branch exists at all (label `no base`) is unchanged: that is issue #219.
- New case in `tests/base.test.sh`; one sentence in `docs/daily-use.md`.

## Capabilities

### New Capabilities

- `base-selection`: how `evidence` and `test-affected` find the commit they diff against. This change adds only the no-merge-base requirement; the rest of base selection (ORCA-69) has no spec yet.

## Impact

- Code: `bin/orca-lc` (`cmd_test_affected`, `cmd_evidence`, one new helper). Tests: `tests/base.test.sh` (one new case). Docs: `docs/daily-use.md`.
- Behaviour: `test-affected` now exits 1 where it used to exit 0 with a wrong test set. No command, flag or config key changes; README, `orca.example.json` and `orca-lc help` are unaffected.
- Reverses one ORCA-69 decision: that change's `design.md` kept `test-affected`'s `HEAD~1` fallback for a base with no merge base.
