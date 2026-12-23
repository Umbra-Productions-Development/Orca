## Why

`orca-lc gate` gives a different result depending on where it runs. A ticket's herdr tab, every orchestrator session and every `orca-apply` / `orca-verifier` subagent export `ORCA_TICKET` (`bin/orca-lc` `tab create --env`). `tests/lib.sh` unsets `ORCA_ROLE` and three `HERDR_*` ids, but not `ORCA_TICKET`, so session naming (`bin/orca-lc`, `tkey "${ORCA_TICKET:-}"`) picks the inherited ticket over the test's project name. `tests/hook-session-start.test.sh` then fails ("herdr startup: the pane is renamed"), and the gate fails on a clean tree from any ticket tab (issue #302, also #259; seen on ORCA-270 / PR #289 and ORCA-209 / PR #290). `HERDR_SOCKET_PATH` and `HERDR_BIN_PATH`, which point at the live herdr, get through as well.

Reproduce: `ORCA_TICKET=abc-1 tests/run.sh` fails; `env -u ORCA_TICKET tests/run.sh` passes.

## What Changes

- `tests/lib.sh` clears every exported `ORCA_*` variable except the suite's own `ORCA_TEST_*` namespace (`ORCA_TEST_TMP`, `ORCA_TEST_REAL_HOME`, `ORCA_TEST_ROOT` and `ORCA_TEST_TOKEN`, which `tests/run.sh` sets, and `ORCA_TEST_JOBS` once PR #342 lands), and every exported `HERDR_*` variable, then sets `HERDR_ENV=0` as today. A new session variable is covered without editing a list. `CLAUDE_SESSION_ID` and `CLAUDE_CONFIG_DIR` stay unset by name, as today.
- New `tests/test-env.test.sh`: sources `tests/lib.sh` in a child bash with session variables, a made-up `ORCA_FOO` and a made-up `ORCA_TEST_FOO` exported, and asserts the session variables and `ORCA_FOO` are gone, `ORCA_TEST_TMP` and `ORCA_TEST_FOO` are kept, and `HERDR_ENV=0`.
- README's test paragraph says the suite clears the calling session's `ORCA_*` and `HERDR_*` variables, so it gives the same result from any tab.

## Impact

- Tests only: `tests/lib.sh`, new `tests/test-env.test.sh`. Docs: `README.md`. No change to `bin/orca-lc`, hooks or config.
- The workaround `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` is no longer needed once this merges.
- Overlap: draft PR #296 (#166) edits other hunks of `tests/lib.sh` and `tests/run.sh`; whichever merges second rebases. PR #342 exports `ORCA_TEST_JOBS` from `tests/run.sh`; keeping `ORCA_TEST_*` means neither PR needs an edit for the other.
- Out of scope: clearing `CLAUDE_*` / `CLAUDECODE` beyond the two names lib.sh already unsets; the discovery `test-env-isolation` (tagged and archived by the orchestrator after merge).
