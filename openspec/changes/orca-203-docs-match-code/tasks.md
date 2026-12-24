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

- [x] 4.1 `bin/orca-lc`: one shared per-file reader and one row format for `discover list` and `triage`; triage's output unchanged for the files orca-lc writes (5.4 adds a file with frontmatter and no `enforced-by:` value).
- [x] 4.2 `bin/orca-lc` `cmd_discover`: dispatch `list` from the same `case` as `set`/`archive`; `list` still creates no directory.
- [x] 4.3 `discover list` prints the slug for untagged rows too; design.md and `tests/discover.test.sh` match (test lock).
- [x] 4.4 `skills/discover/SKILL.md` step 1: say where the discovery files live, so "update that file" can be done.
- [x] 4.5 `skills/orca/SKILL.md` "Discoveries": name `orca-lc discover list` beside `triage`.
- [x] 4.6 `proposal.md`: the `discover list` format line matches the code (`%-9s %s%s\n`, the rule column `  <rule>` only for a file with frontmatter).
- [x] 4.7 `tests/discover.test.sh` header names `discover list` (test lock).
- [x] 4.8 applyChecks, then `orca-lc gate` passes.

## 5. Review fixes (round 2, review of 635e4c7)

- [x] 5.1 `bin/orca-lc` `disc_each`: split over readable lines; no behaviour change.
- [x] 5.2 `bin/orca-lc` `triage_row`: select the files the old `grep -q '^enforced-by: none'` did (prefix match), the same test `discover archive` refuses on; triage's output unchanged for the files orca-lc writes (5.4 adds a file with frontmatter and no `enforced-by:` value).
- [x] 5.3 `bin/orca-lc` `disc_row`: a file with frontmatter always gets the `  <rule>` separator, an empty rule included.
- [x] 5.4 `bin/orca-lc`: a file with frontmatter but no `enforced-by:` value shows as `untagged`, in `discover list` and `triage` alike; recorded in design.md Decisions.
- [x] 5.5 `skills/discover/SKILL.md` step 1: each of `sharedDir` and `discoveriesDir` defaults on its own.
- [x] 5.6 design.md "Docs wording" step 1 matches `skills/discover/SKILL.md` step 1.
- [x] 5.7 Tests (test lock): `orca-lc context`'s "discoveries awaiting enforcement" count; triage's prefix match (5.2); the missing `enforced-by:` row (5.4).
- [x] 5.8 applyChecks, then `orca-lc gate` passes.

## 6. Review fixes (round 3, review of 078faf5)

- [x] 6.1 Tests (test lock): a frontmatter without `enforced-by:` and a body line `enforced-by: hook` is `untagged` in `discover list` and `triage`; `enforced-by:none` (no space) is `none` in both and `discover archive` refuses it.
- [x] 6.2 `bin/orca-lc`: read `enforced-by:` and `rule:` from the frontmatter only, through `fm()`, whitespace trimmed; triage decides `none` from that parsed value (prefix `none`), the same check `discover archive` refuses on.
- [x] 6.3 `bin/orca-lc`: the `disc_each` callback takes explicit values (enforced-by, slug, a frontmatter flag, rule): no file argument, no argument-count convention.
- [x] 6.4 `bin/orca-lc` `cmd_discover`: the `list` path does not compute the discoveries directory.
- [x] 6.5 `tasks.md` 4.1, 5.2 and `proposal.md` What Changes/Impact: state that triage also lists a file with frontmatter and no `enforced-by:` value (5.4).
- [x] 6.6 applyChecks, then `orca-lc gate` passes.

## 7. Review fixes (round 4, review of ab953b8)

- [x] 7.1 `bin/orca-lc` `discover set`: edit `enforced-by:` inside the frontmatter only, inserting the line when the frontmatter has none; a file with no frontmatter dies with a clear message; echo what was written. Tests (test lock): a body-only `enforced-by:` file, a frontmatter with no `enforced-by:`, a file with no frontmatter.
- [x] 7.2 `bin/orca-lc` `fm()`: the same trimming and `key:value` reading, split over readable lines with a comment; design.md Decisions and proposal.md Impact record that handoff and ledger reads use it too; a handoff test that a trimmed or no-space field reads the same (test lock).
- [x] 7.3 `bin/orca-lc` `disc_each`/`disc_row`: frontmatter checked once per file; no has-frontmatter flag in the callback contract, which takes the rule column (`  <rule>`, or empty for a file without frontmatter); triage's output unchanged for the files orca-lc writes.
- [x] 7.4 `bin/orca-lc` `cmd_discover`: no special case for `list` before the subcommand `case`.
- [x] 7.5 `bin/orca-lc` `triage_row`: one `disc_row` call, the label chosen first.
- [x] 7.6 applyChecks, then `orca-lc gate` passes.

## 8. Review fixes (round 5, review of 2028716)

- [x] 8.1 `bin/orca-lc` `disc_hasfm`: a file has frontmatter only when line 1 is `---` and a closing `---` follows; the readers and `discover set` share it. Test (test lock): an unclosed `---` file with a body `enforced-by: hook` lists as untagged with no rule column, and `set` refuses it.
- [x] 8.2 `bin/orca-lc`: one reader of a discovery's enforced-by value and rule column, used by `disc_each` and `discover archive`, one frontmatter check per file; the rule column built in that one place.
- [x] 8.3 `bin/orca-lc`: no `untagged` sentinel; the reader passes the value as written (empty when missing) and `disc_row`/`triage_row` choose the label. A literal `enforced-by: untagged` is decided in design.md Decisions and tested (test lock).
- [x] 8.4 `bin/orca-lc` `fm()` comment: no list of callers.
- [x] 8.5 Test (test lock): `role start`'s ledger reads a handoff field written with trailing whitespace or no space after the colon the same as before.
- [x] 8.6 applyChecks, then `orca-lc gate` passes.

## 9. Review fixes (round 6, review of 8e1d0a6)

- [x] 9.1 `bin/orca-lc` `disc_hasfm`: one process, no pipe, so `pipefail` never turns a SIGPIPE into "no frontmatter". Test (test lock): a large discovery tagged `none` that `discover archive` refuses and `discover list` shows as `none`.
- [x] 9.2 `bin/orca-lc`: one frontmatter boundary for `fm()`, `disc_hasfm` and `disc_set_by`: the lines after a line-1 `---` up to the first following `---` (line 2 included), so an empty frontmatter reads nothing from the body. Handoff and ledger reads unchanged for the files orca-lc writes. Test (test lock): an empty frontmatter whose body has `enforced-by:` and `rule:` lists as untagged with no rule text, and `set` inserts into it.
- [x] 9.3 `bin/orca-lc` `triage_row`: pass the empty value through; only `disc_row` picks the `untagged` label.
- [x] 9.4 `proposal.md` Impact names `tests/role-sessions.test.sh`; proposal What Changes and design.md Decisions record `discover set`'s new behaviour and the empty-frontmatter boundary.
- [x] 9.5 applyChecks, then `orca-lc gate` passes.

## 10. Review fixes (round 7, review of a7b07e6)

- [x] 10.1 `proposal.md` What Changes, `design.md` Decisions, `tasks.md` 4.6: the `discover list` row as the code prints it, `printf '%-9s %s%s\n'` with the rule column `  <rule>` only for a file with frontmatter; a file without frontmatter prints `untagged` padded, then `<slug>`.
- [x] 10.2 applyChecks, then `orca-lc gate` passes.

## 11. Review fixes (round 8, review of e3988b4)

- [x] 11.1 `skills/orca/SKILL.md` Handoffs and design.md Docs wording: one `--as` rule, to take over another session's handoff or when this session has no session id.
- [x] 11.2 `proposal.md` What Changes: the triage bullet names every new case, the unclosed and empty frontmatter listed as untagged and a body-only `enforced-by: none` no longer read.
- [x] 11.3 applyChecks, then `orca-lc gate` passes.

## 12. Review fixes (round 9, review of 6ae064e)

- [x] 12.1 `bin/orca-lc` `fm_set`: drop every frontmatter line `fm()` reads for the field, `key:value` with no space included, so a hand-written field is replaced and `fm()` reads the new value. Test (test lock): `role start`'s resend rewrites a hand-written `sent:`/`sent-to:` with no space, one line each.
- [x] 12.2 `proposal.md` Impact and What Changes: the cmd_triage line matches What Changes, the SessionStart count can drop as well as rise, and the `fm_set` fix is recorded with `fm()`'s no-space read in What Changes and design.md Decisions.
- [x] 12.3 Test (test lock): triage and the SessionStart count skip a file with frontmatter `enforced-by: hook` and a body line `enforced-by: none`.
- [x] 12.4 applyChecks, then `orca-lc gate` passes.

## 13. Review fixes (round 10, PR review)

- [x] 13.1 Rebase onto main: `tests/discover.test.sh` keeps this change's header (with `list`), main's guard line as its first command line above `r=$(new_repo)`, and every `discover list`, `triage` and `set` case; `tests/handoff.test.sh` and `tests/role-sessions.test.sh` keep main's guard line and `temp_dir` calls.
- [x] 13.2 `bin/orca-lc` `disc_set_by`: write to a temp file beside the discovery, then `mv`, as `fm_set` does, and `die` when either step fails, so a failed write exits non-zero and leaves the file whole. Test (test lock): a `set` whose rename fails exits 1, prints the error, and leaves the file and no temp file.
- [x] 13.3 `discover archive` keeps archiving a file with no `enforced-by:` value in its frontmatter (design.md Decisions), a body-only `enforced-by: none` included; proposal.md What Changes says so. Test (test lock): such a file is archived.
- [x] 13.4 applyChecks, then `orca-lc gate` passes.

## 14. Review fixes (round 11, local review of e301dfb)

- [x] 14.1 `bin/orca-lc`: the frontmatter boundary written once, an awk prelude `fm()`, `disc_hasfm`, `disc_set_by` and `fm_set` all start with, so line 1 is checked in every one; one rewrite helper for `disc_set_by` and `fm_set` (temp file beside the file, rename, temp removed and a `die` on failure); comments no longer say the copies agree.
- [x] 14.2 Test (test lock): `tidy` leaves a handoff whose `consumed-by:` holds only whitespace.
- [x] 14.3 applyChecks, then `orca-lc gate` passes.

## 15. Review fixes (round 11 follow-ups, local review of 2dddbae)

- [x] 15.1 `bin/orca-lc` `role start`: the rollback after a failed first prompt runs every step even when `fm_set sent ""` or `fm_set sent-to ""` dies (each in a subshell or the like), removes `$rdir/$sid`, and dies with the rerun message; when a clear failed, the message says to rerun with `--new` (design.md Decisions). `--new` skips the same-body `already sent` check on the handoff's `sent-to` (`sentL`) when `$led` does not exist, so the rerun resends the handoff as is (`resume`); the ledger-file check stays first and unchanged. Tests (test lock): a failed first prompt with an unwritable handoff exits 1, leaves no ledger file, and prints the `--new` message; the same command rerun with `--new` then sends the handoff and first prompt; a rerun without `--new` still prints `already sent`.
- [x] 15.2 `bin/orca-lc` FM_ZONE comment: name the readers and writers that use it (`fm()`, `disc_hasfm`, `disc_set_by`, `fm_set`), and say `handoff consume` and `discover archive` keep their own sed boundary (follow-up issue).
- [x] 15.3 applyChecks, then `orca-lc gate` passes.
- [x] 15.4 Docs for 15.1: `README.md`, `docs/daily-use.md` and `skills/orca/SKILL.md` say `role start --new` resends a same-body handoff that has no ledger file, and name the rollback's `--new` message (done with 15.1's docs commit).
- [x] 15.5 `tests/role-sessions.test.sh`: 15.1's rollback test forces the handoff write failure portably (a fake `mv` that fails into the handoff directory while a flag file exists), not with `chmod a-w`, which does not fail as root or on Git Bash (local review round 3; test lock).
- [x] 15.6 `bin/orca-lc` `role start`: the comment above the already-sent checks states the `--new` / no-ledger-file exception, and the guard's condition is named (local review round 3 suggestion).
- [x] 15.7 applyChecks, then `orca-lc gate` passes.
- [x] 15.8 `README.md` role start sentence: `--new` resends as after a rollback that could not clear the sent stamp (its message names `--new`), not after any failed first prompt, matching `docs/daily-use.md` and the code (local review round 4).
- [ ] 15.9 applyChecks, then `orca-lc gate` passes.
