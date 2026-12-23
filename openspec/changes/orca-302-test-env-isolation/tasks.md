## 1. tests/lib.sh (`orca-lc test-lock on`, reason in the commit body, `test-lock off`)

- [x] 1.1 Replace `ORCA_ROLE HERDR_PANE_ID HERDR_WORKSPACE_ID HERDR_TAB_ID` in the `unset` line with a `compgen -e` loop that unsets every exported `ORCA_*` except `ORCA_TEST_TMP`, and every exported `HERDR_*`. Order it so `ORCA_SRC` and `HERDR_ENV=0` are set after the loop. Keep `unset CLAUDE_SESSION_ID` and `unset CLAUDE_CONFIG_DIR`. Comment why (#302) and why `ORCA_TEST_TMP` stays. (Widened by 5.1: the loop and its comment now keep every `ORCA_TEST_*` name, not only `ORCA_TEST_TMP`.)

## 2. tests/test-env.test.sh (new; same test-lock steps)

- [x] 2.1 Add the cases in design.md "Tests": with session variables and `ORCA_FOO` exported, sourcing lib.sh leaves none of them, keeps `ORCA_TEST_TMP`, and sets `HERDR_ENV=0`.

## 3. Docs

- [x] 3.1 README.md test paragraph (around line 173): the suite clears the calling session's `ORCA_*` and `HERDR_*` variables, so it gives the same result from any tab.

## 4. Verify

- [x] 4.1 `tests/run.sh tests/test-env.test.sh tests/hook-session-start.test.sh` passes with `ORCA_TICKET=abc-1` exported, and fails on `hook-session-start` at the base commit with the same export (state both in the report).
- [x] 4.2 `orca-lc gate` passes from this ticket's tab, without the `env -u` workaround.

## 5. Review: keep the `ORCA_TEST_*` namespace (PR #325 review comment 4915817984)

- [x] 5.1 `tests/lib.sh` (`orca-lc test-lock on`, reason in the commit body, `test-lock off`): the loop keeps every `ORCA_TEST_*` name instead of only `ORCA_TEST_TMP` (`case` pattern `ORCA_TEST_*)`), and the comment above it says the suite's own `ORCA_TEST_*` variables stay (run.sh sets them; `ORCA_TEST_TMP` among them).
- [x] 5.2 `tests/test-env.test.sh` (same test-lock steps): export a made-up `ORCA_TEST_FOO=1` alongside the others and assert it survives with its value; keep the `ORCA_TEST_TMP` assertions; update the header comment to say `ORCA_TEST_*` is kept.
- [x] 5.3 Docs: none. README.md says the suite clears the calling session's `ORCA_*` and `HERDR_*` variables and names no exception; leave it.
- [x] 5.4 `orca-lc test-affected` passes, then `orca-lc gate` passes.
- [x] 5.5 `tests/lib.sh` comment (same test-lock steps; orca-spec review suggestion): describe `ORCA_TEST_*` as the suite's own namespace, what run.sh sets plus the stub settings `sandbox()` in `tests/install-lib.sh` sets and resets. Comment only.
