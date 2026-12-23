## 1. Tests first

- [x] 1.1 `tests/lib.sh`: unset `CLAUDE_CODE_SESSION_ID`. New `tests/session-identity.test.sh` with cases 1–8 in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
  Note (apply): `tests/lib.sh` also unsets `ORCA_TICKET`. A role session's `ORCA_TICKET` leaked into the tests and renamed the identity `name --set` writes, failing `hook-session-start`'s herdr startup case when the gate runs from such a session.
  Note (apply): case 9 in `tests/session-identity.test.sh`, added from review round 1, covers the `peers` `*` mark (task 2.4): the row with this session's id is marked, not the row on the stale `$HERDR_PANE_ID`, and a row without a sid is marked by the session's current pane.
- [x] 1.2 Confirm cases 1 and 2 fail before 2.x; say so in the commit body.

## 2. Identity by session id

- [x] 2.1 `bin/orca-lc`: `my_sid` (design.md "Session id"); `idfile` → `<gitdir>/orca-id-<sid>.json`, none without a session id.
- [x] 2.2 `cmd_name`: no session id → `--set` writes and renames nothing, `name` prints the default (design.md "Identity file").
- [x] 2.3 `my_pane` (design.md "Current pane"); `cmd_name --set` renames `my_pane` and its duplicate-name check skips this session's agent.
- [x] 2.4 `cmd_peers`: `*` on this session's row by `sid`, by `my_pane` when the row has no `sid`.
- [x] 2.5 `hooks/pretool.sh`, `hooks/post-read.sh`: export `CLAUDE_SESSION_ID` from the payload's `session_id` before calling `orca-lc`.
- [x] 2.6 `cmd_tidy`: delete `<gitdir>/orca-session-*.json`.

## 3. Existing tests and docs

- [x] 3.1 Existing tests that act as a session by pane alone get a session id (design.md "Tests"): `handoff`, `hook-post-read`, `role-sessions`, `hook-commit`, `hook-session-start` (test-lock on/off, reason in the commit body).
- [x] 3.2 `skills/orca/SKILL.md`: identity is keyed by the session id and survives a pane move.
- [x] 3.3 Run `orca-lc gate`; it passes.

## 4. Review round 2 (PR #341, Excalimbito)

- [x] 4.1 Rebased onto main (thread PRRT_kwDOU2Irts7IHnBy): `tests/lib.sh` keeps main's #302 loop, TMPDIR check, `safe-rm.sh` and `SANDBOX_HOME`, with `CLAUDE_CODE_SESSION_ID` and `ORCA_TICKET` on its `unset` line; `tests/hook-commit.test.sh` keeps main's guard line before this change's `hook()`; `tests/session-identity.test.sh` opens with the guard line (temp-safety case 7).
- [x] 4.2 `my_pane` resolves the current pane through `herdr pane get "$HERDR_PANE_ID"` before the raw variable (thread PRRT_kwDOU2Irts7IHnB4), so `name --set` after a pane move and `/clear` does not count its own row as a duplicate; case 10 in `tests/session-identity.test.sh`.
- [x] 4.3 Thread PRRT_kwDOU2Irts7IHnB9: `hooks/session-start.sh` header no longer says /branch keeps the pane's identity; `handoff write` over a live handoff says "no identity for this session".
- [x] 4.4 Run `orca-lc gate`; it passes.

## 5. Local review round 2

- [x] 5.1 One own-row rule (design.md "Current pane"): a row is this session's when its session id matches or its pane is `my_pane`; `cmd_name --set`'s duplicate check and `cmd_peers`'s `*` mark both use it. Case 11 in `tests/session-identity.test.sh` (test-lock on/off, reason in the commit body).
- [x] 5.2 Run `orca-lc gate`; it passes.
