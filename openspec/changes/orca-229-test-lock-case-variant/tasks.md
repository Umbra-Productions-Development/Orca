## 1. hooks/pretool.sh

- [x] 1.1 In `test_lock`, before the `testGlob` match, set the case flag per design.md "The match": `-i` when `m` exists and its `tr a-zA-Z A-Za-z` spelling is `-ef` the same file (trailing-newline sentinel kept), else none. Match `testGlob` with `grep -qE`, or `grep -qiE` once the probe passes (6.1 limits it to the part below the repo root). Add a one-line comment saying why (superseded: 7.1 sets the comment, with no length).

## 2. Docs

- [x] 2.1 `README.md` `testGlob` row: on a case-insensitive filesystem the regex is matched ignoring case, so a case-variant name of an existing test is guarded.

## 3. Tests

- [x] 3.1 `tests/pretool-edit-lock.test.sh`: add the cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 3.2 Run `orca-lc test-affected`, then `orca-lc gate`; all pass. Note in the PR that the case-insensitive cases skipped on Linux and the macOS box is open.

## 4. PR #324 review

- [x] 4.1 `hooks/pretool.sh`: the case probe swaps only the part of `m` below the repo root, so a case-sensitive mount point above a case-insensitive repo (WSL `/mnt/c`, a casefold mount) no longer fails the probe.
- [x] 4.2 `design.md` Risks and README's `testGlob` row: limit the mixed-case-sensitivity risk to directories inside the repo.
- [x] 4.3 `tests/pretool-edit-lock.test.sh`: print a SKIP line when the case-insensitive cases skip (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 4.4 Task 1.1 wording matches the code's `grep_flags=-qE` / `-qiE` (superseded: since 6.1 and 7.1 the code sets `hit`, no flag variable).

## 5. PR #324 local review

- [x] 5.1 `hooks/pretool.sh`: probe only when `testGlob` is set; `-qiE` only when the swapped spelling differs from `m`; the comment says when the `*)` branch runs (superseded: 6.1 and 7.1 removed that branch). `design.md` "The match" follows.
- [x] 5.2 `proposal.md` "What Changes": the swap is below the repo root, and the case-sensitive case runs where the case-insensitive ones skip.

## 6. PR #324 local review, round 2

- [x] 6.1 `hooks/pretool.sh`: ignore case only below the repo root; the root keeps the case-sensitive match. The root is normalised through `abspath`, so `m` (`/c/...` on Git Bash) and the root share one spelling, and the probe strips the root only where `m` lies under it. One-line comment (superseded: 7.1 sets the comment, with no length).
- [x] 6.2 `tests/pretool-edit-lock.test.sh`: a repo under a `Tests` directory with glob `[/\\]tests[/\\]`: an existing non-test file is allowed, and on a case-insensitive filesystem `TESTS/a.sh` is still blocked (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 6.3 `design.md` "The match" and Risks, README's `testGlob` row, task 1.1 and the proposal's What Changes wording follow 6.1.

## 7. PR #324 local review, round 3

- [x] 7.1 `hooks/pretool.sh`: after the case-sensitive match of `m`, once the probe passes, match ignoring case only the part below the repo root (from its leading `/`), for every glob; drop the whole-path branch and the root probe. Flat block, a comment on why only that part, and one on the `.` sentinel.
- [x] 7.2 `tests/pretool-edit-lock.test.sh`: a repo under a `Tests` directory with glob `[/\\]tests[/\\].*\.sh$`: an existing `src/a.sh` is allowed on every filesystem; the repos' setup sits together before their asserts (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 7.3 `design.md` "The match" step 3, Risks and "Tests", README's `testGlob` row, the proposal's Impact, and tasks 4.4 and 5.1 follow 7.1.

## 8. PR #324 local review, round 4

- [x] 8.1 Tasks 1.1 and 6.1 note that 7.1 supersedes their one-line comment.

## 9. PR #324 review by Excalimbito

- [x] 9.1 `hooks/pretool.sh`: take the path below the repo root from `git -C "$anc" rev-parse --show-prefix` plus the rest of `m` after `$anc/`, not by cutting the root off `m`, so a root typed in another case than git spells it is still probed; the probe needs the swap to differ from that unswapped spelling.
- [x] 9.2 `tests/pretool-edit-lock.test.sh`: on a case-insensitive filesystem, Edit, Write and MultiEdit of `base`'s `src/a.TEST.sh` and `dir`'s `TESTS/a.sh` under the root typed as `REPO` exit 2 (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [ ] 9.3 `design.md` "The match" and "Tests" follow 9.1 and 9.2.
