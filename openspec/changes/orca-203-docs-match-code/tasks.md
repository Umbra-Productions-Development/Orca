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

- [x] 3.1 `orca-lc test-affected` passes, then `orca-lc gate` passes. Tick "Verified on Linux" in the PR notes.

## 4. Review fixes (review of 37cfde9)

- [x] 4.1 `bin/orca-lc`: one shared per-file reader and one row format for `discover list` and `triage`; triage's output unchanged.
- [x] 4.2 `bin/orca-lc` `cmd_discover`: dispatch `list` from the same `case` as `set`/`archive`; `list` still creates no directory.
- [x] 4.3 `discover list` prints the slug for untagged rows too; design.md and `tests/discover.test.sh` match (test lock).
- [x] 4.4 `skills/discover/SKILL.md` step 1: say where the discovery files live, so "update that file" can be done.
- [x] 4.5 `skills/orca/SKILL.md` "Discoveries": name `orca-lc discover list` beside `triage`.
- [x] 4.6 `proposal.md`: the `discover list` format line matches the code (`%-9s %s  %s`).
- [ ] 4.7 `tests/discover.test.sh` header names `discover list` (test lock).
- [ ] 4.8 applyChecks, then `orca-lc gate` passes.
