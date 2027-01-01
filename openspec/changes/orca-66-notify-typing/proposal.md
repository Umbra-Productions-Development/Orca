## Why

`orca-lc notify` delivers with `herdr agent prompt` (bin/orca-lc, `cmd_notify`), which pastes the text into the target pane's input box and presses Enter. It refuses only a `blocked` peer. When the user is typing in that pane, the half-written draft is submitted glued to the `[orca from …]` message: the user loses the draft and the agent gets one prompt mixing an unfinished instruction with a peer report (issue #66). It happens on every notify target, not only orchestrators: the issue comment of 2026-10-20 shows it twice in an advisor session receiving from an orchestrator, one draft losing its instruction.

It is still open: `cmd_notify` on main is unchanged, and herdr 0.9.5's `agent prompt` documents "text followed by encoded Enter as one ordered submission" with no check of the input buffer.

## What Changes

- Before sending, `notify` reads the target pane (`herdr pane read --source visible --ansi`) and looks for a draft in Claude Code's input box: text after `❯ ` between the last two `─` rules, multi-line included, dim prompt-suggestion text ignored.
- No draft: send as today, `sent to …`.
- A draft: nothing is typed into the pane. The message is written to a per-session queue keyed by the recipient's session id, and a detached deliverer (`orca-lc notify --deliver <file>`) re-reads the pane every few seconds and sends it as its own prompt once the input is empty (the user submitted or cleared the draft). `notify` prints `queued for <sid8> <name>: the user is typing; delivers when the input clears (<file>)`.
- No input box recognized (not Claude Code, or a changed layout): send as today, printing `(input box not recognized)`.
- The deliverer gives up after `notifyQueueTimeoutMin` (new key, default 60), leaving the message queued. A session-id queue whose session is gone (exited, or another session in its pane) moves the message to the inbox of the ticket in the recipient's cwd or name, or leaves it queued when there is none; a `pane-<id>` queue whose pane is empty leaves it queued. The recipient's `orca-lc context` (SessionStart) and `orca-lc inbox read` drain its session queue as they drain the ticket inbox today.
- The herdr test stub learns `pane read` and `agent list` fixtures; a new test covers the draft, clear-then-deliver, dim-suggestion and unrecognized-screen cases.

## Impact

- Code: `bin/orca-lc` (`cmd_notify`, a new draft check and deliverer, `cmd_inbox read`, `cmd_context`, `tidy`). Tests: `tests/stub/herdr`, new `tests/notify-typing.test.sh`. Docs: `docs/daily-use.md`, `README.md` (config table), `orca.example.json`, `skills/orca/SKILL.md` (Identity, peers, messages), `orca-lc help`.
- Behaviour: a notify to a pane where the user is typing is delayed until the input clears instead of merging with the draft. Every other notify behaves as today. Exit status stays 0 on sent and queued.
- Related: #341 (ORCA-70) keys session identity by session id; the queue uses the same key. #13 (per-session prompt queue) and #81 (advisor inbox) describe the same queue shape; this change does not do their scheduling, one-at-a-time draining or advisor routing.
- Out of scope: delivering through `SendMessage` (the issue's third direction): `notify` is a shell command and cannot call it.
