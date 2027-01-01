## 1. Tests first

- [x] 1.1 `tests/stub/herdr`: `agent list` prints `$HERDR_STUB/agents.json` and `pane read` prints `$HERDR_STUB/screen` when present (design.md "Tests"; `orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 Capture a live Claude Code input box (empty, with a draft, with a dim suggestion) through `herdr pane read --source visible --ansi` as fixtures; confirm which SGR marks the suggestion.
- [x] 1.3 New `tests/notify-typing.test.sh` with cases 1–6 of design.md "Tests"; confirm cases 1, 2, 5 and 6 fail before 2.x and say so in the commit body.

## 2. Draft check and notify

- [x] 2.1 `bin/orca-lc` `pane_draft <pane>` → `draft` | `empty` | `unrecognized` (design.md "Detecting a draft").
- [x] 2.2 `cmd_notify`: the three paths and their output lines (design.md "notify").
- [x] 2.3 Session queue write: key, file fields, `leak_guard` (design.md "Session queue").

## 3. Deliverer

- [x] 3.1 `orca-lc notify --deliver <file>`: the loop, claim by `mv`, archive, timeout (design.md "Deliverer").
- [x] 3.2 `notifyQueueTimeoutMin` read with default 60, `0` no limit.

## 4. Draining

- [x] 4.1 `cmd_inbox read` (no ticket argument) also drains the own session queue; `orca-lc context` shows it.
- [x] 4.2 `orca-lc tidy` prunes the session queues' `archive/`.

## 5. Docs and gate

- [x] 5.1 `docs/daily-use.md` (notify line), `skills/orca/SKILL.md` (Identity, peers, messages), `orca-lc help`: notify queues while the user is typing and prints which path it took.
- [x] 5.2 `README.md` config table and `orca.example.json`: `notifyQueueTimeoutMin`.
- [x] 5.3 Run `orca-lc gate`; it passes.

## 6. Review fixes

- [x] 6.1 Deliverer: a queue keyed by session id finds the recipient by sid and sends to its current pane (design.md "Deliverer" step 4, test 9).
- [x] 6.2 Deliverer: a message whose session is gone (another sid in its pane, as after `/clear`) moves to the ticket inbox its `to-ticket:` line names (design.md "Deliverer" step 5, test 10).
- [x] 6.3 `inbox_write`: an unwritable queue folder fails with a message and a non-zero exit (design.md "Session queue").
- [x] 6.4 `notify_deliver`: the send/wait/orphan rule reads in one place (`deliver_step`), and the recorded `to-pane:` stays the fallback lookup while the current pane is read and sent to (design.md "Deliverer" step 4).
- [x] 6.5 Deliverer: a queue keyed by session id whose session exited (no agent reports the sid, none in the recorded pane) moves to its `to-ticket:` inbox (design.md "Deliverer" steps 4-5, test 11).
- [x] 6.6 `inbox_write`: a queue folder that cannot be created fails with `could not write <file>, nothing queued` and a non-zero exit (design.md "Session queue").
- [x] 6.7 `tests/notify-typing.test.sh`: the recipient's ticket never comes from the temp path (tests 8, 10 and 11 pass under a TMPDIR holding a ticket-like segment).
