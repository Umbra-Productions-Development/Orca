## 1. Tests first

- [x] 1.1 `orca-lc test-lock on`. `tests/stub/gh`: `pr list` treats an empty `--head` as no filter (design.md "Stub").
- [x] 1.2 `tests/worktree.test.sh`: add cases 1–6 from design.md "Tests". Confirm each fails on the current code (`orca-lc test-affected`), then `orca-lc test-lock off`. The commit body gives the reason for both test edits.

## 2. Fix (`bin/orca-lc` `cmd_worktree` `down`)

- [x] 2.1 Argument parsing: `--force` and `--ignore-stack-failure` in any order; anything else gives the usage error (design.md step 1).
- [x] 2.2 Refuse a detached HEAD without `--force`, before the merged-PR query (step 3).
- [x] 2.3 Check `stackDown`'s status: stop with the retry lines, or warn and go on under `--ignore-stack-failure` (step 5).
- [x] 2.4 Check removal: `git worktree remove` status and the directory still existing; on failure die with the kept/retry message (step 7).
- [x] 2.5 Skip `git branch -D` when the branch is empty (step 8).

## 3. Docs

- [x] 3.1 `orca-lc help` `worktree` line: `down <ticket> [--force] [--ignore-stack-failure]`.
- [x] 3.2 `docs/daily-use.md` (the `worktree down` bullet): the detached-HEAD refusal, the stop on a failed `stackDown` with its override, and the non-zero exit when removal fails.

## 4. Verify

- [x] 4.1 Run `orca-lc gate`; it passes. A test broken by the stub change is fixed in the test, not in the stub.

## 5. Review fixes (PR #295, Excalimbito's review)

- [x] 5.1 `tests/worktree.test.sh`: the gh stub's directory comes from `temp_dir`, as main requires since #350.
- [x] 5.2 Partial removal: when `git worktree remove` fails and `git worktree list --porcelain` no longer lists the worktree, `down` says removal was partial, that leftovers are in the directory, and that the directory and local branch are removed by hand; exit stays non-zero. Test first (design.md "Partial removal").
- [x] 5.3 The failing-stackDown case asserts a `linkPaths` link is kept, so the assertion fails if `down` drops links before `stackDown`.
- [x] 5.4 The empty `--head` regex also catches `--head` logged as the last argument.
- [x] 5.5 The failing-stackDown case asserts the retry hint repeats the flags given.

## 6. Review fixes (local review, round 1)

- [x] 6.1 The `stackDown` and removal retry hints repeat each flag once, however often it was given.
- [x] 6.2 `tests/worktree.test.sh`: `detached()` takes the repo, the worktree directory and the ticket as arguments.
- [x] 6.3 `tests/worktree.test.sh`: the empty `--head` regex carries a comment on the stub log line it reads.
- [x] 6.4 `tests/worktree.test.sh`: the detached-HEAD case H-2 asserts `refs/heads/h-2/work` survives.
- [x] 6.5 `bin/orca-lc`: the removal outcome (removed, kept, partial) comes from a `wt_remove` helper next to `stack_run`, so the `down` arm reads flat; behaviour and messages unchanged.

## 7. Review fixes (PR #295, Excalimbito's second review)

- [x] 7.1 `wt_remove` captures `git worktree list --porcelain` before searching it and treats a failed list as `kept` (design.md "Reading the worktree list"). Test first: case 9 from design.md "Tests" (test-lock, reason in the commit body).
- [x] 7.2 `down` refuses a directory at the ticket's path that git does not list as a worktree, with `not a worktree of this repo`, before the branch read, stackDown and the link removal, with or without `--force` (design.md step 2). Test first: case 8 from design.md "Tests".
- [x] 7.3 `docs/daily-use.md` (the `worktree down` bullet): the not-a-worktree refusal.
- [ ] 7.4 Run `orca-lc gate`; it passes.
