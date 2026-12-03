## 1. Tests first

- [ ] 1.1 `tests/stack.test.sh`: cases 1 and 2 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`); commit before 2.1.
- [ ] 1.2 Confirm case 1 fails on the unchanged code (exit 128) through `orca-lc test-affected`; say so in the commit body.

## 2. Fix

- [ ] 2.1 `bin/orca-lc` `cmd_stack rebase`: when no branch is unmerged, skip the checkout, print `stack fully merged: nothing to rebase` and the `next:` line (linked worktree: `orca-lc worktree down <TICKET>`; main checkout: `git checkout <base>`), exit 0 (design.md "Fix").

## 3. Docs and gate

- [ ] 3.1 `docs/daily-use.md`, stack paragraph: once every PR in the stack has merged, `stack rebase` says so and points at `orca-lc worktree down <ticket>`.
- [ ] 3.2 Run `orca-lc gate`; it passes.
