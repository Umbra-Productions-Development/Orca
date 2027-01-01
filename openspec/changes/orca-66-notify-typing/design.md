## Detecting a draft

herdr has no API for a pane's input buffer; the screen is the only source. `pane_draft <pane>` runs `herdr pane read <pane> --source visible --ansi` and:

1. finds the last two rules (Claude Code draws its input box between two, the status lines below the second). A rule is a line made only of `─`, or one that starts and ends with `─` with text between: Claude Code writes a session's title into the top rule (`──── my session title ─`). Table borders start with `├` or `└`, so they never count;
2. takes the lines between them. When the first starts with `!` (after SGR codes are stripped), the box is in shell mode and counts as **draft**, empty or not: a message pasted there would run as a shell command. Otherwise the first must start with `❯`, else the box is **unrecognized**;
3. strips the `❯ ` prompt and, from every line, any run drawn in the dim style Claude Code uses for prompt suggestions (SGR `2`, or the grey foreground `38;2;153;153;153` it uses for the empty prompt and hints; apply confirms which against a live pane and records the sample in the test fixture);
4. returns **draft** when what is left holds any non-space character, **empty** otherwise.

A read that fails (herdr refuses, the pane is gone) counts as unrecognized.

## notify

`cmd_notify`, for a live, non-blocked target:

- **empty** → `herdr agent prompt` as today; `sent to <sid8> <name> <cwd>`.
- **unrecognized** → `herdr agent prompt` as today; `sent to … (input box not recognized)`. A pane we cannot parse keeps working instead of silently holding messages.
- **draft** → queue (below), start the deliverer detached (`setsid nohup orca-lc notify --deliver <file> >/dev/null 2>&1 &`, plain `nohup … &` where `setsid` is missing; `ORCA_NOTIFY_DELIVERER=off` starts none, so the tests run the deliverer in the foreground themselves), print `queued for <sid8> <name>: the user is typing; delivers when the input clears (<file name>)`. Exit 0.

The no-live-session path (ticket inbox) is unchanged.

## Session queue

`<shared>/inbox/session/<key>/`, where `<key>` is the recipient's session id (`.sid` from `agents_json`, the first 8 characters, as `peers` prints it), or `pane-<pane id>` when herdr reports no session id, the pane id's `:` written as `-` since Windows paths cannot hold a colon. This is the same key #341 (ORCA-70) moves session identity to. Each file is written like an inbox file (`from:`, `at:`, blank line, text) plus the `to-pane:` line the deliverer reads back (the pane it watches and sends to) and, when the recipient's cwd or name carries a ticket (`ticketPattern`), a `to-ticket:` line naming that ticket. The text passes `leak_guard` first, as `inbox send` does; a hit queues nothing and exits as `inbox send` does. A queue folder that cannot be created or written fails with `could not write <file>, nothing queued` and a non-zero exit, never `queued for`.

## Deliverer

`orca-lc notify --deliver <file>` loops every 3 seconds:

1. the file is gone → exit 0 (the recipient drained it);
2. `notifyQueueTimeoutMin` (default 60; `0` means no limit) has passed since the epoch the file name starts with (the second the message was queued; `at:` is ISO 8601, which `date` cannot parse portably) → exit 0, file left in the queue;
3. `herdr agent list` fails or prints something other than its JSON → wait and try again;
4. the recipient is looked up in that raw list: for a queue keyed by session id, the agent whose sid starts with the key, whose current pane the deliverer then reads and sends to (herdr gives a pane moved to another workspace a new id), else the agent in the recorded pane; for a `pane-<id>` queue, the agent in that pane. Neither there: a `pane-<id>` queue → exit 0, file left in the queue; a queue keyed by session id → its session exited (as `role retire` leaves it), step 5's move. The raw list, not `agents_json`, which keeps only sessions whose cwd is a worktree root: a recipient that moved into a subdirectory is still there;
5. the queue is keyed by session id, no agent reports that sid, and the recorded pane's agent reports another or there is none → the session ran `/clear`, exited, or ended and another started in the pane (as `role start` does in a retired role's tab), and the message is not the new one's. Nothing would read that queue again, so the file moves to the inbox of the ticket its `to-ticket:` line names, as a `notify` to a ticket with no live session queues there, and the deliverer exits 0; a file without that line stays in the queue. A pane whose agent reports no sid yet → wait. A `pane-<id>` queue has no session to compare;
6. status `blocked` → wait;
7. `pane_draft` is **draft** → wait;
8. otherwise touch the file and claim it with an atomic `mv` to `<file>.sending`, which keeps the fresh mtime (a failed `mv` means the recipient drained it: exit 0); a file with no text is archived unsent; else `herdr agent prompt` to the pane with the header and text, then move it to the queue's `archive/`. A refused prompt (the target turned `blocked` after the list, say) moves it back and the loop goes on.

Passing failures never end the deliverer: only the timeout, a drained file and a gone recipient do. This matters beyond `notify`: `role start` sends its first prompt through `cmd_notify`, which returns 0 on a queued message, so the handoff is stamped as sent and a rerun prints `already sent`; the deliverer is what still gets the prompt there.

## Draining

`cmd_inbox read` with no ticket argument also drains `inbox/session/<own sid8>/` (`me id`) and, inside herdr, `inbox/session/pane-<own pane id>/`, printing `--- inbox: <file>` as for the ticket inbox, so `orca-lc context` shows a message whose deliverer gave up at the next session start. The pane queue is drained because the sender keys the queue by pane whenever herdr reports no session id for the target; nothing else would ever read it. Each file is claimed by moving it into `archive/` before it is printed, so a drain and a deliverer never both hand it on. A `<file>.sending` untouched for over 5 minutes is a deliverer killed mid-send (a send is one herdr call) and is drained the same way. `orca-lc tidy` prunes the session queues' `archive/` with the same age rule as the ticket inbox.

## The race

`notify` and the deliverer read the screen right before `agent prompt`. A keystroke typed between that read and the paste still merges; herdr has no atomic send-if-empty. The window is the duration of one `herdr` call, against today's whole-turn exposure.

## Tests

`tests/stub/herdr`: `agent list` prints `$HERDR_STUB/agents.json` when present; `pane read` prints `$HERDR_STUB/screen` when present. New `tests/notify-typing.test.sh` (test-lock on/off by apply):

1. Screen with a draft → no `agent prompt` in the calls, output says `queued for`, one queue file holds the text; the screen fixture is untouched.
2. Then the fixture is cleared and the deliverer is run in the foreground → exactly one `agent prompt` carrying `[orca from` and the text; the queue file is in `archive/`.
   A multi-line draft, a CRLF draft, a draft under a titled top rule and a shell-mode box (with a command, and empty) queue the same way.
3. A dim suggestion after `❯` → sent at once, `sent to`.
4. A screen with no input box → sent, `(input box not recognized)`.
5. Queue file drained by `inbox read` before the deliverer runs → the deliverer exits 0 with no prompt.
6. Target gone from `agent list` → the deliverer exits, file stays.
7. A failed `agent list` once and a refused prompt once → the deliverer keeps looping and sends the message on a later try; a recipient whose cwd moved into a subdirectory is still found; a prompt herdr always refuses leaves the file queued (never `.sending`) while the deliverer keeps trying. The stub's `$HERDR_STUB/list-fail-once` and `prompt-fail-once` files make the next call fail.
8. Another session in the target's pane (its sid does not start with the queue's sid8), the recipient's cwd and name carrying no ticket → the deliverer exits, no prompt, file stays; a pane with no sid → it waits.
11. The recipient exited (no agent reports its sid, none in its pane) and its name carries a ticket → no prompt; the file is in that ticket's inbox.
9. The recipient's pane moved to another workspace (a new pane id, the same sid) → the deliverer reads and sends to the new pane.
10. The recipient ran `/clear` (a new sid in its pane) and its name carries a ticket → no prompt; the file is in that ticket's inbox and `inbox read <ticket>` prints it.

## Decisions

- Detect a draft by reading the pane (`herdr pane read --source visible --ansi`), the `❯` lines between the last two `─` rules, dim suggestion text ignored — user (recommended, accepted).
- On a draft: queue and start a detached deliverer that sends once the input is empty, after a submit or a clear; no hook changes — user (recommended, accepted).
- The deliverer stops after `notifyQueueTimeoutMin` (default 60) or when the target is gone; the message stays queued and is drained by the recipient's `orca-lc context` / `inbox read` — user (recommended, accepted).
- Queue keyed by the recipient's session id under `<shared>/inbox/session/<sid8>/`, aligned with #341; ticket-addressed messages keep the ticket inbox — user (recommended, accepted).
- Output: `sent to …`, `queued for <sid8> <name>: the user is typing; delivers when the input clears (<file>)`, and `(input box not recognized)` when sending to an unparsed pane; all exit 0 — user (recommended, accepted).
- Re-read the pane right before each send; the remaining check-to-paste window is accepted and documented — user (recommended, accepted).
- Tests through herdr stub fixtures for `pane read` and `agent list`, covering draft, clear-then-deliver, dim suggestion and unrecognized screen — user (recommended, accepted).
- Delivery through `SendMessage` is out of scope — user (recommended, accepted).
- Proceed after confirming the bug is still present on main and in herdr 0.9.5 — user.
- `inbox read` drains the own pane queue as well as the session-id one, since a queue keyed by pane has no other reader; the pane-reuse risk is recorded under Risks — apply (review finding on draining).
- The timeout counts from the epoch in the file name, not `at:` — apply (review finding on the deliverer timeout).
- A `.sending` file older than 5 minutes is drained by `inbox read` — apply (review finding on deliverer crash recovery).
- The deliverer finds the pane in the raw `herdr agent list`, retries a failed list, and after a refused prompt puts the file back and keeps looping, all bounded by `notifyQueueTimeoutMin` — apply (review finding on deliverer resilience).
- The deliverer compares the queue key's sid8 with the pane agent's `sid` and leaves the message queued when they differ, waiting while the pane reports no sid — apply (review finding on pane reuse).
- A rule line may carry text between a leading run of `─` and a closing `─`, so a titled session's box is read; a box whose first line starts with `!` is shell mode and always a draft, as seen on a live Claude Code pane (a pink `!` prompt between the rules) — apply (review finding on draft detection).

- `inbox_write` checks the write's status, so an unwritable queue or ticket inbox fails with a message instead of reporting the message queued — apply (review finding on `inbox_write`).
- A message whose session is gone (another sid in its pane, as after `/clear`) moves to the ticket inbox named by the `to-ticket:` line recorded at queue time from the recipient's cwd or name, instead of staying in a queue nothing reads; with no ticket it stays — apply (review finding on the deliverer's session id check).
- A queue keyed by session id finds its recipient by that id and uses the pane it is in now, falling back to the recorded pane; a `pane-<id>` queue keeps the pane lookup — apply (review finding on the deliverer's pane lookup).
- A queue keyed by session id whose session no agent reports and whose recorded pane is empty (the session exited, as `role retire` leaves it) moves to its `to-ticket:` inbox as the `/clear` case does, instead of staying in a queue nothing reads — apply (review finding on the exited session's queue).

## Risks

- A message whose session went away (ran `/clear`, exited, or was replaced in its pane) and whose recipient had no ticket in its cwd or name stays in that session's queue, read only if the session is resumed.
- herdr reuses pane ids: a message queued by pane for a session that has since gone is delivered to, or drained by, the next session in that pane. This only happens when herdr reported no session id for the target; a queue keyed by session id is compared with the pane's sid and never reaches another session.

- Claude Code may change its input box drawing; the unrecognized path then sends as today, so the failure mode is the current bug, not lost messages.
- A deliverer outlives the sender's session by design; it is bounded by the timeout and exits when the target goes away.
