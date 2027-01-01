## 1. Tests first

- [x] 1.1 Add the four cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`); commit them before 2.x.
- [x] 1.2 Confirm cases 1, 2, 3 and 4 fail before 2.x; say so in the commit body.

## 2. Code

- [x] 2.1 `bin/orca-lc`: add `base_branch` (design.md "Normalising baseBranch"), empty after the strip reading as `main`.
- [x] 2.2 `pick_base` and `cmd_stack` read the base through `base_branch`.
- [x] 2.3 `cmd_init`: an existing `baseBranch` starting with `origin/` is proposed without it (design.md "init").

## 3. Docs and gate

- [x] 3.1 README config table: the `baseBranch` row as in design.md "Docs".
- [x] 3.2 Run `orca-lc gate`; it passes, and cases 1–4 pass.

## 4. Review round 2

- [x] 4.1 `pick_base` sets `base_name` for its callers, not `base_branch`, the function's name.
- [x] 4.2 `cmd_init`'s baseBranch repair reads flat and says why only an `origin/` string is touched.
- [x] 4.3 Test: a baseBranch of exactly `origin/` reads as `main` (evidence), `init --yes` writes `main`, and an existing empty one stays empty.
- [x] 4.4 Test: `test-affected` with `"baseBranch":"origin/main"` diffs against origin/main.
- [x] 4.5 Test: `stack rebase` with `"baseBranch":"origin/main"` rebases onto origin/main.
- [x] 4.6 Run `orca-lc gate`; it passes.

## 5. Review round 3

- [x] 5.1 `cmd_init`'s baseBranch repair: the type and prefix check, the read and the re-encode on separate lines; behaviour unchanged.
- [x] 5.2 Test: `stack add` through gh-stack with `"baseBranch":"origin/main"` runs `gh stack init --base main` (design.md Tests case 8).
- [x] 5.3 Test: `stack rebase` after the top merged with `"baseBranch":"origin/main"`, no unmerged branch left, stays on its branch and prints `next: git checkout main`, not `origin/main` (#191; design.md Tests case 9).
- [x] 5.4 Run `orca-lc gate`; it passes.

## 6. Review round 4

- [x] 6.1 Rebase onto main; this branch's `tests/base.test.sh` cases renumber after main's case 15 (#88).
- [x] 6.2 Test: the #275 cases in `tests/stack.test.sh` take temp dirs through `temp_dir`, not `mktemp -d`.
- [x] 6.3 Test: case 9 follows main's #191: a fully merged stack's rebase stays on its branch and its hint names `main`, not `origin/main`.
- [x] 6.4 Run `orca-lc gate` on top of main; it passes.
