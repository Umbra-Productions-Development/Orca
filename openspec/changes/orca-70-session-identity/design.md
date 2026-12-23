## Session id

One helper, `my_sid`, says which session is running `orca-lc`. It prints the first non-empty value of:

1. `CLAUDE_SESSION_ID`: exported by a hook from its payload's `session_id` (`hooks/session-start.sh` already does; `hooks/pretool.sh` and `hooks/post-read.sh` start doing so before they call `orca-lc`). The payload is authoritative inside a hook, after `/clear` too;
2. `CLAUDE_CODE_SESSION_ID`: set by Claude Code in every Bash tool call. Checked during exploration: in this session it equals herdr's `agent_session.value` for the pane;
3. with `inherdr`, `herdr pane get "$HERDR_PANE_ID"` → `.result.pane.agent_session.value`: the fallback for runtimes other than Claude Code. It reads through the pane id, so it carries the old weakness, and only where nothing better exists.

Each is kept only when it matches `^[A-Za-z0-9._-]+$`, so it is safe in a file name; a value that does not match is skipped and the next source is tried. No source gives a value: `my_sid` prints nothing.

All three values belong to the process, not to the pane, so they survive `herdr pane move`.

## Identity file

`idfile` becomes `<gitdir>/orca-id-<sid>.json`. With no session id there is no identity file:

- `orca-lc name` prints the default it prints today when the file is missing (`id:""`, `role:"session"`, the ticket from the tree);
- `orca-lc name --set` writes nothing and renames nothing;
- `me_tag` names the pane, `pane:<HERDR_PANE_ID>`, as today.

The JSON written keeps its fields (`id`, `name`, `ticket`, `role`, `pane`, `cwd`); `pane` records the pane at the time of writing and is informational only. Nothing reads identity by pane any more, so a session that lands on a pane id another session used reads nothing of that session's.

The new prefix, `orca-id-` rather than `orca-session-`, makes every old pane-keyed file recognisable by name.

## Current pane

A helper `my_pane` finds the session's current pane: with `inherdr` and a session id, the `pane_id` of the agent in `herdr agent list` whose `agent_session.value` is the session id; when herdr lists none (at SessionStart herdr may not have seen the session yet; after a pane move and `/clear` herdr still shows the old session id), the `pane_id` that `herdr pane get "$HERDR_PANE_ID"` answers, which follows a move; the raw `$HERDR_PANE_ID` when that answers nothing or outside herdr. It is used by:

- `cmd_name --set`: `herdr agent rename "$(my_pane)" …`;
- the own-row rule, one rule for both its users: a herdr agent row is this session's when its session id is this session's id, or its `pane_id` is `my_pane`. The pane half is what covers a pane move followed by `/clear`, where herdr still lists the row under the old session id. `cmd_name --set`'s duplicate-name check skips the own row instead of comparing with `$HERDR_PANE_ID`, and `cmd_peers` puts the `*` mark on it.

The pane-id fallback is what keeps a startup rename working before herdr reports the session. The `nested_agent` guard stays as it is.

## Forks

`hooks/session-start.sh` keeps skipping `name --set` for `source: fork`. A `/fork` or `/branch` copy runs under its own session id, so it reads no identity and its header names its pane: it never sends under the parent's identity.

## Old files

`cmd_tidy` deletes `<gitdir>/orca-session-*.json` in the worktree it runs in (`tidy` runs from the SessionStart hook, so each worktree is cleaned when a session starts there). `orca-id-*.json` files of sessions that ended stay: no other session can read them.

## Leaves (Windows) case

A comment on #70 reports that `role start`, run from one session, renamed that session's herdr agent. Renaming `my_pane` by session id instead of `$HERDR_PANE_ID` removes the path where a session renames a pane id it inherited. The root cause on native Windows is not verified here; the orchestrator gets a follow-up to check it there.

## Tests

New `tests/session-identity.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). Fixture: `new_repo`; a herdr stub on `PATH` that logs its calls and answers `agent list` with agents whose `agent_session.value` and `pane_id` the test sets, and `pane get` likewise.

1. **moved pane keeps identity**: `name --set` with `CLAUDE_SESSION_ID=s-one`, `HERDR_PANE_ID=pane-a`; then `orca-lc name` with `CLAUDE_SESSION_ID=s-one`, `HERDR_PANE_ID=pane-b` prints `id` `s-one` and the same name.
2. **no one else sends under it**: with `CLAUDE_SESSION_ID=s-two`, `HERDR_PANE_ID=pane-a`, `orca-lc name` prints an empty `id`, and an `inbox send` file's `from:` line reads `pane:pane-a`, not `s-one`.
3. **no session id, no identity**: with no session id set and no herdr, `name --set` writes no `orca-id-*` file.
4. **Claude Code's id**: with only `CLAUDE_CODE_SESSION_ID=s-one`, `orca-lc name` prints `s-one`'s identity.
5. **herdr fallback**: with `HERDR_ENV=1` and neither env id, `name --set` keys the identity by the stub's `pane get` `agent_session.value`.
6. **rename goes to the current pane**: in herdr with `HERDR_PANE_ID=pane-old` and the stub listing session `s-one` on `pane-new`, `name --set` calls `agent rename pane-new …`, never `pane-old`; with the stub listing no agent for the session, it renames `pane-old`.
7. **duplicate-name check**: the stub lists this session (on another pane) already named `proj-apply`; `name --set` keeps `proj-apply` rather than taking `proj-apply2`.
8. **tidy**: an `orca-session-pane-x.json` in the git dir is gone after `orca-lc tidy`; an `orca-id-*.json` stays.
9. **peers mark**: `peers` marks the row carrying this session's id, not the row on a stale `$HERDR_PANE_ID`; a row without a session id is marked by the session's current pane (added from review round 1).
10. **moved and cleared**: after a pane move and `/clear`, herdr lists the agent under its old session id; `name --set` resolves the current pane through `herdr pane get` on the stale pane id, keeps its own name rather than counting its row as a duplicate, and renames the pane herdr resolves (added from the PR review, thread PRRT_kwDOU2Irts7IHnB4).
11. **peers mark, moved and cleared**: in the case 10 state (herdr lists this session's row under its old session id, on the pane `herdr pane get` resolves for the stale pane id), `peers` marks that row with `*`, and no other row (added from local review round 2).

`tests/lib.sh` also unsets `CLAUDE_CODE_SESSION_ID`, so a test never reads the id of the session running it. Existing tests that set identity by pane alone get a session id added, keeping what they assert: `tests/handoff.test.sh` (`as`), `tests/hook-post-read.test.sh` (`write`), `tests/role-sessions.test.sh` (the bare `name --set` and the `HERDR_PANE_ID=` calls that act as a session) and `tests/hook-commit.test.sh`. `tests/hook-session-start.test.sh` reads identity under each case's session id; its fork cases keep their meaning (the parent's identity is untouched and the copy has none).

Cases 1 and 2 fail before the change and pass after it.

## Docs

The orca skill's identity line (`skills/orca/SKILL.md`, "Identity, peers, messages") says identity is keyed by the session id and survives a pane move.

## Decisions

- The session id comes from `CLAUDE_SESSION_ID` (hook payload), else `CLAUDE_CODE_SESSION_ID`, else herdr `agent_session.value` for `$HERDR_PANE_ID` — user (Q1, recommended, accepted).
- Identity is `<gitdir>/orca-id-<sid>.json`; no session id means no identity and a `pane:<id>` header — user (Q2, recommended, accepted).
- Forks keep skipping `name --set`; a fork's own session id gives it no identity — user (Q3, recommended, accepted).
- Rename, the `peers` `*` mark and the duplicate-name check find the current pane by session id in `herdr agent list`, falling back to `$HERDR_PANE_ID` only when herdr does not list the session — user (Q4, recommended, accepted).
- `tidy` deletes old `orca-session-*.json` files; `orca-id-*` files of ended sessions stay; the new prefix tells them apart — user (Q5, recommended, accepted).
- The Windows `role start` rename comment counts as covered by renaming by session id; native Windows verification is a follow-up in Portability — user (Q6, recommended, accepted).
- New `tests/session-identity.test.sh`; `tests/lib.sh` unsets `CLAUDE_CODE_SESSION_ID` — user (Q7, recommended, accepted).
- Session-id values are kept only when filename-safe; `pretool.sh` and `post-read.sh` export `CLAUDE_SESSION_ID` from their payload; existing tests that act as a session by pane alone get a session id — propose, following from Q1 and Q2.
- `my_pane`'s fallback resolves `$HERDR_PANE_ID` through `herdr pane get` before using it raw, so a moved and cleared session does not count its own row as a duplicate name — Excalimbito, PR #341 review round 2 (thread on `bin/orca-lc` `my_pane`, Should fix).
- `peers` marks `*` by the same own-row rule as `name --set`'s duplicate check (session id matches, or pane is `my_pane`), so the moved-and-cleared row is starred as main starred it by pane — propose, local review round 2 (Should fix on `cmd_peers` and `cmd_name`, sources orca-spec and orca-complexity), following the PR #341 review round 2 decision on `my_pane`.

## Risks

- `CLAUDE_CODE_SESSION_ID` is Claude Code's environment, not a documented contract; if it disappears, hooks still carry the payload's id and herdr is the fallback.
- A session running when this lands has no `orca-id-*` file until its next SessionStart; meanwhile its messages name its pane.
- A subagent shares its parent's session id and so its identity, as it does today through the shared pane.
- The own-row rule's pane half trusts `my_pane`: if `herdr pane get` on a stale `$HERDR_PANE_ID` answered another session's pane, `name --set` and `peers` would both take that row for this session's. They share the rule, so they never disagree.
