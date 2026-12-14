# Design: tests start from a clean session environment

## Context

Established facts:

- `tests/run.sh` runs each test file as `ORCA_TEST_TMP=<dir> bash -c '. lib.sh; cd "$TMPDIR"; . <file>; …'`; the child inherits the caller's whole environment.
- `tests/lib.sh:5`: `unset ORCA_ROLE HERDR_PANE_ID HERDR_WORKSPACE_ID HERDR_TAB_ID CLAUDE_SESSION_ID`. Line 3 exports `HERDR_ENV=0`. Line 8 reads `ORCA_TEST_TMP` into `TMPDIR`; `tests/install-keep.test.sh` and `tests/install-config-dir.test.sh` read `ORCA_TEST_TMP` too. `ORCA_SRC` is assigned by lib.sh itself (line 2) and is not exported.
- A herdr tab created by `role start` exports `ORCA_ROLE` and `ORCA_TICKET`; `stack_run` exports `ORCA_TICKET` and `ORCA_WORKTREE`. herdr itself exports `HERDR_ENV`, `HERDR_PANE_ID`, `HERDR_TAB_ID`, `HERDR_WORKSPACE_ID`, `HERDR_SOCKET_PATH`, `HERDR_BIN_PATH` (seen in a live ticket session).
- The other `ORCA_*` names `bin/orca-lc` and `install.sh` read (`ORCA_SID_WAIT`, `ORCA_PS_STOP`, `ORCA_MEMINFO`, `ORCA_INIT_PROMPT_STDIN`, `ORCA_INSTALL_PROMPT_STDIN`) are test hooks that tests set after lib.sh is sourced; clearing an inherited value first only makes runs reproducible.
- PR #342 exports `ORCA_TEST_JOBS` from `tests/run.sh`, and its `run_case` reads `${ORCA_TEST_JOBS:-1}`: a loop that keeps only `ORCA_TEST_TMP` would unset it, and `install.test.sh` cases would run one at a time with no error (PR #325 review comment https://github.com/Umbra-Productions-Development/Orca/pull/325#discussion_r4915817984).
- `compgen -e` lists exported variable names in bash 3.2 (macOS) and Git Bash alike.

## Change

- In `tests/lib.sh`, replace the `ORCA_ROLE HERDR_*` part of the line-5 unset with a loop over `compgen -e` that unsets each name matching `ORCA_*` (except `ORCA_TEST_*`, the suite's own namespace: run.sh's variables such as `ORCA_TEST_TMP`, and the stub settings `tests/install.test.sh` sets and resets itself) or `HERDR_*`. It runs before line 2's `ORCA_SRC` assignment and the `HERDR_ENV=0` export, or those lines move after it, so both keep their values. `CLAUDE_SESSION_ID` and `CLAUDE_CONFIG_DIR` keep their named unsets.
- Comment on the loop: why (the gate gives the same result from any tab; #302) and why `ORCA_TEST_*` is kept (the suite's own variables: run.sh sets them, `ORCA_TEST_TMP` among them).

## Tests

New `tests/test-env.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

- Run `env ORCA_TICKET=abc-1 ORCA_ROLE=apply ORCA_WORKTREE=/x ORCA_FOO=1 ORCA_TEST_FOO=1 HERDR_SOCKET_PATH=/x HERDR_PANE_ID=p ORCA_TEST_TMP=<fresh empty dir> bash -c '. "$ORCA_SRC/tests/lib.sh"; compgen -e; echo "HERDR_ENV=$HERDR_ENV TMP=$ORCA_TEST_TMP"'`.
- Assert the output names none of `ORCA_TICKET`, `ORCA_ROLE`, `ORCA_WORKTREE`, `ORCA_FOO`, `HERDR_SOCKET_PATH`, `HERDR_PANE_ID`; that `ORCA_TEST_TMP` is still set to the dir given and `ORCA_TEST_FOO` is still `1`; and that `HERDR_ENV=0`.
- The fresh dir must be empty with no `home` in it, since lib.sh runs `mkdir "$HOME"` there.
- Then `ORCA_TICKET=abc-1 tests/run.sh` passes as a whole, checked once by hand in the apply report, not as a test (it would run the suite inside itself).

## Overlap

- Draft PR #296 (#166) adds `no_timeout_path` to `tests/lib.sh` after `native()` and rewrites the `tests/run.sh` loop. Different hunks; whichever merges second rebases.

## Decisions

- Clear every exported `ORCA_*` except `ORCA_TEST_TMP` with a `compgen -e` loop, not a longer explicit list — user (recommended, accepted); the exception widened by the next decision.
- Keep the whole `ORCA_TEST_*` namespace, not only `ORCA_TEST_TMP`, so run.sh's `ORCA_TEST_JOBS` (PR #342) and any later suite variable survive lib.sh — user, applying Excalimbito's PR #325 review suggestion (https://github.com/Umbra-Productions-Development/Orca/pull/325#discussion_r4915817984).
- Clear every exported `HERDR_*` too, then `HERDR_ENV=0` as today — user (recommended, accepted).
- `CLAUDE_*` stays as today: only `CLAUDE_SESSION_ID` and `CLAUDE_CONFIG_DIR` unset by name — user (recommended, accepted).
- Regression test is a new `tests/test-env.test.sh` with a made-up `ORCA_FOO` proving the wildcard — user (recommended, accepted).
- Discovery `test-env-isolation` is tagged (`discover set … tests/test-env.test.sh`) and archived by the orchestrator after merge, not in this change — user (recommended, accepted).

## Risks

- A future test that needs a caller-supplied `ORCA_*` knob gets it cleared. Mitigation: such a knob is set inside the test, after lib.sh, as every current one is; only `ORCA_TEST_*`, the suite's own namespace, is kept.
- `ORCA_TEST_*` is not only what run.sh sets: `tests/install.test.sh` also uses it for stub settings (`ORCA_TEST_UNAME`, `ORCA_TEST_PLUGINS`, `ORCA_TEST_PLUGIN_LIST_STATUS`), and lib.sh does not clear them. Those cases give the same result from any caller only because `sandbox()` resets them itself (unsets `ORCA_TEST_PLUGINS` and `ORCA_TEST_PLUGIN_LIST_STATUS`, exports `ORCA_TEST_UNAME=Linux`); a later test that reads an `ORCA_TEST_*` setting must reset it the same way. A caller exporting an `ORCA_TEST_*` name of its own reaches the tests; that namespace is the suite's, not a session's.
