## Flow of `down` after the change

1. Parse arguments: the ticket, then `--force` and `--ignore-stack-failure` in any order. Anything else gives `usage "worktree down <ticket> [--force] [--ignore-stack-failure]"`.
2. `[ -d "$dir" ] || die "no worktree at $dir"` (unchanged). Then the directory has to be a worktree of this repo: `git -C "$main" worktree list --porcelain` has a `worktree $dir` line. When it has none (an independent clone at the ticket's path, a leftover of a partial removal), `die "$dir is not a worktree of this repo; nothing removed"`, with or without `--force`. This runs before step 3, because `branch --show-current` in such a directory reads that directory's own branch. The list is captured into a variable before it is searched (see "Reading the worktree list"); when `git worktree list` itself fails, `down` dies with git's error and removes nothing.
3. `branch=$(git -C "$dir" branch --show-current)`. When it is empty and `--force` is not given:
   `die "worktree $dir is on a detached HEAD (rebase or bisect in progress?); finish it or pass --force to tear down anyway"`.
4. Without `--force`: the merged-PR query (unchanged). It now never runs with an empty branch.
5. `stack_run "$t" "$dir" stackDown`. When it returns non-zero:
   - without `--ignore-stack-failure`: `die` with `stackDown failed; worktree $dir kept`, then the retry lines `retry: orca-lc worktree down <t> <the flags given>` and `tear down anyway: orca-lc worktree down <t> <the flags given> --ignore-stack-failure`. Nothing has been removed at this point: the links, the herdr workspace and the worktree are all still in place.
   - with it: print `WARNING: stackDown failed; its stack may still be running. Run by hand: <the stackDown command from config>` and go on.
   `stack_run` returns 0 when `stackDown` is unset (unchanged), so a project without a stack is unaffected.
6. Remove the `.orca` and `linkPaths` links, then the herdr workspace (unchanged).
7. Removal: when `$dir` still exists, run `git -C "$main" worktree remove --force "$dir"` and keep its status. Removal failed when that status is non-zero, or when `$dir` still exists afterwards. That second check also covers the herdr path, where `herdr worktree remove` may have removed the directory itself or failed silently. On failure: `die` with `could not remove worktree $dir; it is kept. Fix the cause above and rerun: orca-lc worktree down <t> <the flags given>`, plus, inside herdr, `(orca-lc worktree up <t> reopens its workspace)`. git's own error is already printed above it, because its stderr is not redirected.
   When git dropped the registration while failing (`git -C "$main" worktree list --porcelain` has no `worktree $dir` line), a rerun cannot work: the directory is no longer a worktree and `branch --show-current` reads nothing. `die` then says `removal of worktree $dir was partial; git no longer tracks it. Its leftovers are in $dir: remove that directory and the local branch <branch> by hand`, without the rerun hint (see "Partial removal").
8. Run `git branch -D "$branch"` only when the branch is non-empty (unchanged otherwise), then `torn down $t; remote branch untouched`.

The refusals in steps 2, 3 and 5 come before any removal. A failed step 7 leaves the links and the herdr workspace removed. That is the order ORCA-133's locked-worktree tests already assert (the `.orca` link is gone after a failed down). A rerun of `down` works from that state, and `worktree up` puts the links and workspace back, except after a partial removal (step 7), which is cleaned by hand.

## Partial removal

`git worktree remove --force` that cannot delete a file (a root-owned directory left by a container, a file open on Windows) deletes what it can, drops the registration, and exits non-zero. The worktree is then neither kept nor removed. The test reproduces it with a read-only subdirectory holding a file: `git worktree remove` cannot unlink the file, fails, and no longer lists the worktree.

## Reading the worktree list

`git worktree list --porcelain | grep -qxF "worktree $dir"` is wrong under `set -o pipefail`: `grep -q` exits on its first match, and once the list is longer than the pipe buffer (about 4 KB, a few dozen worktrees) `git` gets SIGPIPE and the pipeline fails though the line was found. `wt_remove` then reports an intact worktree as `partial`. Every read of the list (the registration check in step 2 and `wt_remove`'s kept/partial decision in step 7) captures it first, `list=$(git -C "$main" worktree list --porcelain)`, then searches the variable. In `wt_remove`, a failed `git worktree list` counts as `kept`: without the list, `down` cannot tell that the registration is gone, and `kept` is the answer that sends the user to a rerun instead of to deleting a directory by hand.

## Stub

In `tests/stub/gh`, `pr list` changes from `select(.headRefName==$h)` to `select($h=="" or .headRefName==$h)`, so an empty or missing `--head` returns every PR in the state asked for, as real gh does. Other `pr list` callers that pass no `--head` (for example `cmd_review_queue`) see the full list now. The gate shows whether any test depended on the old filter; such a test is fixed, not the stub.

## Tests (`tests/worktree.test.sh`)

All are test edits: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`. The stub change is a test edit too.

1. **#138 locked worktree**: `up`, `git worktree lock`, `down --force` → exit 1; output contains `cannot remove a locked working tree` and `kept`; no `torn down`; directory still exists; local branch still exists.
2. **#197 failing stackDown**: config `stackDown: "echo down-ran; exit 3"`; `up`, `down --force` → exit 1; output contains `down-ran`, `stackDown failed`, `--ignore-stack-failure`; no `torn down`; worktree, its `.orca` link (or directory) and branch still in place.
3. **#197 override**: same config, `down --force --ignore-stack-failure` → exit 0; output contains `WARNING: stackDown failed` and the command text `echo down-ran; exit 3`; `torn down`; directory gone. Also once with the flags in the other order.
4. **#210 detached HEAD refused**: the stub holds one merged PR on another branch; `up`, commit, untracked file, `git checkout --detach`; `down` (no `--force`) → exit 1; output contains `detached HEAD`; directory and untracked file still there; `$GH_STUB/calls` holds no `pr list` with an empty `--head`.
5. **#210 detached HEAD forced**: as 4 with `--force` → exit 0, `torn down`, no `local branch` line.
6. **Partial removal**: a read-only subdirectory holding a file makes `git worktree remove --force` fail after dropping the registration → exit 1; output contains `partial` and `by hand`; no `kept`, no `torn down`; local branch still exists. Skipped when running as root, where the read-only directory does not stop the delete.
7. **Unknown flag**: `down X-1 --bogus` → usage error, exit non-zero, worktree untouched.
8. **Not a worktree of this repo**: an independent `git clone` sits at the ticket's worktree path; `down --force` → exit 1; output contains `not a worktree of this repo`; no `by hand`, no `torn down`; the clone, its files and any `.orca` or `linkPaths` link in it are untouched; `stackDown` did not run.
9. **Long worktree list**: enough extra worktrees that `git worktree list --porcelain` passes 4 KB, then the locked-worktree case (1) → output contains `kept`, not `partial`.

The ORCA-133 locked-worktree cases stay as they are; they assert no exit status, so the now non-zero exit does not break them.

## Decisions

- One openspec change for #138, #197 and #210 in one PR, with a new `worktree-down` spec capability (ADDED requirements, since there is no `openspec/specs` baseline yet) — decided by: user (delegated: recommended option).
- A failed stackDown is overridden by a new flag, `--ignore-stack-failure`, not by `--force`. #197's own reproduction runs `down --force` and calls the teardown wrong, and `--force` already means "skip the checks on the work" — decided by: user (delegated: recommended option).
- `down` takes its flags in any order after the ticket and rejects an unknown flag with a usage error — decided by: user (delegated: recommended option).
- A detached HEAD is refused without `--force`, checked before the merged-PR query. With `--force`, teardown goes on and `git branch -D` is skipped — decided by: user (delegated: recommended option).
- Guard order: detached HEAD, merged PR, stackDown, then removal. Every refusal happens before anything is removed — decided by: user (delegated: recommended option).
- Removal fails when `git worktree remove` exits non-zero or the directory is still there afterwards. On failure, `down` exits 1, says the worktree is kept and how to retry, skips `git branch -D`, and does not print `torn down` — decided by: user (delegated: recommended option).
- `git worktree remove` keeps a single `--force`, so a locked worktree is still refused. A lock is the user's explicit intent — decided by: user (delegated: recommended option).
- Links and the herdr workspace are still removed before `git worktree remove`. ORCA-133's tests assert that order, and a rerun or `worktree up` recovers from it — decided by: user (delegated: recommended option).
- Retry hints repeat the flags the user gave. The `--ignore-stack-failure` warning names the configured `stackDown` command to run by hand — decided by: user (delegated: recommended option).
- `tests/stub/gh` treats an empty `--head` as no filter, matching real gh (#210's finding). A test that relied on the old filter is fixed, not the stub — decided by: user (delegated: recommended option).
- Out of scope: `up`'s stackUp-failure hint, a silent `git branch -D` failure after a successful remove — decided by: user (delegated: recommended option).
- A partial removal (git fails but no longer lists the worktree) gets its own message: leftovers in the directory, remove it and the local branch by hand, exit non-zero. "Kept, rerun" was wrong there, since a rerun refuses the unregistered directory — decided by: Excalimbito's review of PR #295 (bin/orca-lc thread on the removal message), adopted by the user's apply handoff.
- `down` refuses, before stackDown and before any link is removed, a directory at the ticket's path that `git worktree list` does not list, with `not a worktree of this repo`, whatever the flags — decided by: Excalimbito's review of PR #295 (https://github.com/Umbra-Productions-Development/Orca/pull/295#pullrequestreview-6563116298, should fix on `worktree down`), adopted by the user on 2026-12-31.
- The worktree list is captured before it is searched, never piped into `grep -q`, and `wt_remove` treats a failed `git worktree list` as `kept` — decided by: Excalimbito's review of PR #295 (same review, blocker on `wt_remove` under pipefail), adopted by the user on 2026-12-31.
- `orca-lc help`'s `worktree` line and `docs/daily-use.md` document the new flag and refusals — decided by: user (delegated: recommended option).

## Risks

- Scripts that pass extra arguments to `down` now get a usage error. No caller in this repo does: the tests and docs pass only `--force`.
- Real gh treating an empty `--head` as no filter is taken from #210's report (a read-only check against a real repo returned 30 merged PRs). The fix does not depend on it, since `gh` is no longer called with an empty branch.
