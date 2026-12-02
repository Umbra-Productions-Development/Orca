## 1. Test first

- [x] 1.1 `tests/base.test.sh` case 15 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). Commit it before 2.x and confirm it fails there; say so in the commit body.

## 2. Merge base

- [x] 2.1 `bin/orca-lc`: add `merge_base_or_die` next to `pick_base` (design.md "Merge base helper").
- [x] 2.2 `cmd_test_affected`: replace the `|| mb=$(git rev-parse HEAD~1)` fallback with `mb=$(merge_base_or_die "$base") || exit 1`.
- [x] 2.3 `cmd_evidence`: use the same helper, still before the redirect.

## 3. Docs and gate

- [ ] 3.1 `docs/daily-use.md`, the `test-affected`/`evidence` base paragraph: both exit with `no merge base between HEAD and <base>` when the base shares no history with `HEAD`, as in a shallow clone that does not reach the fork point.
- [ ] 3.2 Run `orca-lc gate`; it passes, case 15 included.
