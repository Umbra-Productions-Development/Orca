## 1. Guard test

- [x] 1.1 `tests/workflows.test.sh` as in design.md "Guard test" (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 Confirm it fails on the current `actions/checkout@v4`, naming `secrets.yml:18`; say so in the commit body.

## 2. Pin

- [x] 2.1 Re-run `git ls-remote https://github.com/actions/checkout refs/tags/v4.4.0`; stop and report if it does not name `11d5960a326750d5838078e36cf38b85af677262`.
- [x] 2.2 `.github/workflows/secrets.yml:18`: `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0`.
- [x] 2.3 `orca-lc test-affected` passes `tests/workflows.test.sh`, then `orca-lc gate` passes.

## 3. Review suggestions

- [x] 3.1 `tests/workflows.test.sh`: unwrap a quoted `uses:` value before matching, require a full `# vMAJOR.MINOR.PATCH` comment, and extend the self-checks to both (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 3.2 `tests/workflows.test.sh`: find the `uses` key bare, quoted and in a flow mapping; fail a flow-mapping `uses` asking for block style; fail a block-scalar `uses` naming the ref on the next line; hold the pattern in a double-quoted variable; move the per-file scan into a function and add the fixture self-check, all as in design.md "Guard test" steps 2–5 (`orca-lc test-lock on`, reason in commit body citing PR #284 review comments 4915890592, 4915890606, 4915890613, `test-lock off`).
- [x] 3.3 Confirm the review's scratch fixture (comment 4915890592) now fails five times, and a `uses: >-` fixture names its ref; say so in the commit body. Then `orca-lc test-affected` and `orca-lc gate` pass.
