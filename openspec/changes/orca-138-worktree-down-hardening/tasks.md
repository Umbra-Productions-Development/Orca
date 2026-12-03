## 1. Tests first

- [x] 1.1 `orca-lc test-lock on`. `tests/stub/gh`: `pr list` treats an empty `--head` as no filter (design.md "Stub").
- [x] 1.2 `tests/worktree.test.sh`: add cases 1–6 from design.md "Tests". Confirm each fails on the current code (`orca-lc test-affected`), then `orca-lc test-lock off`. The commit body gives the reason for both test edits.

## 2. Fix (`bin/orca-lc` `cmd_worktree` `down`)

- [x] 2.1 Argument parsing: `--force` and `--ignore-stack-failure` in any order; anything else gives the usage error (design.md step 1).
- [x] 2.2 Refuse a detached HEAD without `--force`, before the merged-PR query (step 3).
- [ ] 2.3 Check `stackDown`'s status: stop with the retry lines, or warn and go on under `--ignore-stack-failure` (step 5).
- [ ] 2.4 Check removal: `git worktree remove` status and the directory still existing; on failure die with the kept/retry message (step 7).
- [ ] 2.5 Skip `git branch -D` when the branch is empty (step 8).

## 3. Docs

- [ ] 3.1 `orca-lc help` `worktree` line: `down <ticket> [--force] [--ignore-stack-failure]`.
- [ ] 3.2 `docs/daily-use.md` (the `worktree down` bullet): the detached-HEAD refusal, the stop on a failed `stackDown` with its override, and the non-zero exit when removal fails.

## 4. Verify

- [ ] 4.1 Run `orca-lc gate`; it passes. A test broken by the stub change is fixed in the test, not in the stub.
