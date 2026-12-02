## 1. Guard test

- [ ] 1.1 `tests/workflows.test.sh` as in design.md "Guard test" (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [ ] 1.2 Confirm it fails on the current `actions/checkout@v4`, naming `secrets.yml:18`; say so in the commit body.

## 2. Pin

- [ ] 2.1 Re-run `git ls-remote https://github.com/actions/checkout refs/tags/v4.4.0`; stop and report if it does not name `11d5960a326750d5838078e36cf38b85af677262`.
- [ ] 2.2 `.github/workflows/secrets.yml:18`: `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0`.
- [ ] 2.3 `orca-lc test-affected` passes `tests/workflows.test.sh`, then `orca-lc gate` passes.
