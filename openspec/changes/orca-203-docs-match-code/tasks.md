## 1. discover list

- [x] 1.1 `tests/discover.test.sh`: add the `discover list` cases in design.md "Test" (`orca-lc test-lock on`, reason in commit body, `orca-lc test-lock off`); confirm they fail before 1.2 via `orca-lc test-affected`.
- [x] 1.2 `bin/orca-lc` `cmd_discover`: add the `list` branch per design.md "`discover list`", without creating the directory.
- [x] 1.3 `orca-lc help`: add `discover list` to the discover lines. README lists no discover subcommands, so it needs nothing beyond 2.3 (applyChecks).

## 2. Docs

- [x] 2.1 `skills/discover/SKILL.md`: step 1 uses `orca-lc discover list`; step 3 adds `reference` (wording in design.md "Docs wording").
- [x] 2.2 `docs/daily-use.md` "Discoveries": add `reference` and `discover list`.
- [x] 2.3 `README.md` "Configuration": "`orca-lc init` writes it" → "`orca-lc init` writes the config".
- [x] 2.4 `skills/orca/SKILL.md` "Handoffs": the no-session-id `--as` sentence.

## 3. Verify

- [ ] 3.1 `orca-lc test-affected` passes, then `orca-lc gate` passes. Tick "Verified on Linux" in the PR notes.
