## Why

`orca-lc worktree down` (bin/orca-lc, `cmd_worktree` `down`) reports `torn down` and exits 0 in three cases where it should stop. All three were reproduced on main at the start of this change (scratch repos, stub gh, `HERDR_ENV=0`):

- **#138**: `git worktree remove` fails, for example on a locked worktree. git prints `fatal: cannot remove a locked working tree`, then orca-lc prints `torn down ABC-1` and exits 0. The worktree is still there.
- **#197**: the exit status of `stack_run … stackDown` is thrown away. With `stackDown: "echo down-ran; exit 3"`, `down abc-4 --force` prints `down-ran` and `torn down ABC-4`, exits 0, and removes the worktree. That worktree was the only place `stackDown` could be rerun from, so the ticket's containers and volumes stay behind.
- **#210**: on a detached HEAD, `git branch --show-current` prints nothing, and `gh pr list --head ""` applies no head filter. The merged-PR guard then passes whenever the repo has any merged PR. `down abc-5` (no `--force`) removed a worktree that held a commit only on the detached HEAD plus an untracked file, and exited 0. `tests/stub/gh` filters on `headRefName==""`, unlike real gh, which hid this.

## What Changes

- `down` refuses a detached HEAD unless `--force` is given. It checks this before the merged-PR query, so `gh` is never called with an empty `--head`. Under `--force` on a detached HEAD, `down` skips `git branch -D`.
- `down` checks the exit status of `stackDown`. When it fails, `down` stops before touching anything, keeps the worktree and exits non-zero. The new flag `--ignore-stack-failure` tears down anyway and prints a warning that names the `stackDown` command to run by hand. `--force` keeps its single meaning: skip the safety checks on the work, not on the stack.
- `down` checks that the worktree is actually gone. When `git worktree remove` fails, or the directory is still there afterwards, `down` exits non-zero, says the worktree was kept and how to retry, skips `git branch -D`, and does not print `torn down`.
- `down` accepts its flags in any order after the ticket and rejects an unknown flag with a usage error. Before this change, every argument after the first one was ignored.
- `tests/stub/gh`: an empty `--head` means no filter, as with real gh.
- Tests in `tests/worktree.test.sh` cover each case; `orca-lc help`'s `worktree` line and `docs/daily-use.md` gain the new flag and refusals.

## Capabilities

### New Capabilities
- `worktree-down`: what `orca-lc worktree down` checks before tearing down and what it reports when a step fails.

## Impact

- Code: `bin/orca-lc` (`cmd_worktree` `down`, help line). Tests: `tests/worktree.test.sh`, `tests/stub/gh`. Docs: `docs/daily-use.md`.
- New flag `--ignore-stack-failure` on `worktree down`. No config key changes; `orca.example.json` is unaffected.
- Behaviour change: an unknown argument to `down` is now a usage error.
- Out of scope: the `up` stackUp-failure hint (`tear down: orca-lc worktree down <t> --force`) stays as it is; `git worktree remove` keeps its single `--force`, so a locked worktree is still refused; a failing `git branch -D` after a successful remove stays silent.
