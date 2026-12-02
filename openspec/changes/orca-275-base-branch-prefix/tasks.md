## 1. Tests first

- [x] 1.1 Add the four cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`); commit them before 2.x.
- [ ] 1.2 Confirm cases 1, 2, 3 and 4 fail before 2.x; say so in the commit body.

## 2. Code

- [ ] 2.1 `bin/orca-lc`: add `base_branch` (design.md "Normalising baseBranch"), empty after the strip reading as `main`.
- [ ] 2.2 `pick_base` and `cmd_stack` read the base through `base_branch`.
- [ ] 2.3 `cmd_init`: an existing `baseBranch` starting with `origin/` is proposed without it (design.md "init").

## 3. Docs and gate

- [ ] 3.1 README config table: the `baseBranch` row as in design.md "Docs".
- [ ] 3.2 Run `orca-lc gate`; it passes, and cases 1–4 pass.
