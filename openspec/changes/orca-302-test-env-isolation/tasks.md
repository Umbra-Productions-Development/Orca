## 1. tests/lib.sh (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 1.1 Replace `ORCA_ROLE HERDR_PANE_ID HERDR_WORKSPACE_ID HERDR_TAB_ID` in the line-5 unset with a `compgen -e` loop that unsets every exported `ORCA_*` except `ORCA_TEST_TMP`, and every exported `HERDR_*`. Order it so `ORCA_SRC` (line 2) and `HERDR_ENV=0` (line 3) are set after the loop. Keep `unset CLAUDE_SESSION_ID` and `unset CLAUDE_CONFIG_DIR`. Comment why (#302) and why `ORCA_TEST_TMP` stays.

## 2. tests/test-env.test.sh (new; same test-lock steps)

- [ ] 2.1 Add the cases in design.md "Tests": with session variables and `ORCA_FOO` exported, sourcing lib.sh leaves none of them, keeps `ORCA_TEST_TMP`, and sets `HERDR_ENV=0`.

## 3. Docs

- [ ] 3.1 README.md test paragraph (around line 173): the suite clears the calling session's `ORCA_*` and `HERDR_*` variables, so it gives the same result from any tab.

## 4. Verify

- [ ] 4.1 `tests/run.sh tests/test-env.test.sh tests/hook-session-start.test.sh` passes with `ORCA_TICKET=abc-1` exported, and fails on `hook-session-start` at the base commit with the same export (state both in the report).
- [ ] 4.2 `orca-lc gate` passes from this ticket's tab, without the `env -u` workaround.
