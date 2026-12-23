## Why

`orca-lc name --set` writes a session's identity to `<gitdir>/orca-session-$HERDR_PANE_ID.json` (`bin/orca-lc`, `idfile`), and everything that reads identity, the `[orca from ...]` header on `notify` and `inbox send` included, finds it by the pane id in the process environment. A process's `HERDR_PANE_ID` never changes, but `herdr pane move` gives the pane a new id. A moved session's identity is then keyed by a pane id herdr no longer uses, and a later session that lands on that id reads it and sends under the first session's id and name. In practice this produced messages carrying one session's id that another session wrote, and two sessions both acting as one ticket's orchestrator (issue #70). A comment on the issue reports a related case on native Windows: the session that ran `orca-lc role start` had its own herdr agent renamed to the new role's name.

## What Changes

- Identity is keyed by the session id: `<gitdir>/orca-id-<sid>.json`. The session id is `CLAUDE_SESSION_ID` (set by a hook from its payload), else `CLAUDE_CODE_SESSION_ID` (Claude Code's environment), else herdr's `agent_session.value` for `$HERDR_PANE_ID`. A session with no session id has no identity, and its message header names its pane, as it does today without an identity file.
- The pane id is used only to find the session's current pane: the `name --set` rename, the duplicate-name check and the `peers` `*` mark find the pane herdr lists with this session id, and use `$HERDR_PANE_ID` only when herdr does not list it yet.
- Forks still skip `name --set`; a `/fork` or `/branch` copy has its own session id, so it reads no identity.
- `orca-lc tidy` deletes the old pane-keyed `orca-session-*.json` files.
- `hooks/pretool.sh` and `hooks/post-read.sh` export `CLAUDE_SESSION_ID` from their payload before calling `orca-lc`, as `hooks/session-start.sh` does.
- New `tests/session-identity.test.sh`: a moved session keeps its identity, a new session on the old pane id gets none, and the rename goes to the session's current pane.

## Impact

- Code: `bin/orca-lc` (`idfile`, a new session-id helper and current-pane helper, `cmd_name`, `me_tag`, `cmd_peers`, `cmd_tidy`); `hooks/pretool.sh`, `hooks/post-read.sh`. Tests: new `tests/session-identity.test.sh`; `tests/lib.sh` and the existing tests that set identity by pane alone. Docs: the orca skill's identity line.
- Behaviour: a session started before this change loses its identity once and gets it back on its next SessionStart (`/clear`, resume, restart); until then its header names its pane. No command, flag or config key changes.
- Out of scope: verifying the Windows rename case on native Windows (follow-up, Portability); pruning identity files of sessions that ended.
