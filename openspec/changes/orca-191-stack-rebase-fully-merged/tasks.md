## 1. Tests first

- [x] 1.1 `tests/stack.test.sh`: cases 1 and 2 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`); commit before 2.1.
- [x] 1.2 Confirm case 1 fails on the unchanged code (exit 128) through `orca-lc test-affected`; say so in the commit body.

## 2. Fix

- [x] 2.1 `bin/orca-lc` `cmd_stack rebase`: when no branch is unmerged, skip the checkout, print `stack fully merged: nothing to rebase` and the `next:` line (linked worktree: `orca-lc worktree down <TICKET>`; main checkout: `git checkout <base>`), exit 0 (design.md "Fix").

## 3. Docs and gate

- [x] 3.1 `docs/daily-use.md`, stack paragraph: once every PR in the stack has merged, `stack rebase` says so and points at `orca-lc worktree down <ticket>`.
- [x] 3.2 Run `orca-lc gate`; it passes.

## 4. Review suggestions (PR #299, both reviews; user: fix each or say why it stays)

- [x] 4.1 `bin/orca-lc`: a `tupper` helper next to `tkey` and a `linked_worktree` helper next to `main_root`; the `next:` lines use them as plain if/else, and the inline `echo … | tr '[:lower:]' '[:upper:]'` copies become `tupper` (`ports_for` keeps its `printf`: `cksum` reads the bytes, and `echo` would add a newline and move the ports).
- [x] 4.2 `bin/orca-lc`: the `worktree down` hint only for a worktree at the ticket's `wt_dir`, where `worktree down` finds it; any other linked worktree gets `next: git worktree remove <path>`. design.md "Fix" step 3 and the spec say so.
- [x] 4.3 `tests/stack.test.sh`: a linked worktree outside `wt_dir` with no ticket gets the `git worktree remove` hint; the `<branch> merged; local branch kept` lines print before `stack fully merged`; the main-checkout case leaves no stack config (test edit: `orca-lc test-lock on`/`off`).
