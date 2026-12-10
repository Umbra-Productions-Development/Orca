## 1. Tests first

- [x] 1.1 `tests/stub/herdr`: `agent list` prints `$HERDR_STUB/agents.json` and `pane read` prints `$HERDR_STUB/screen` when present (design.md "Tests"; `orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 Capture a live Claude Code input box (empty, with a draft, with a dim suggestion) through `herdr pane read --source visible --ansi` as fixtures; confirm which SGR marks the suggestion.
- [x] 1.3 New `tests/notify-typing.test.sh` with cases 1–6 of design.md "Tests"; confirm cases 1, 2, 5 and 6 fail before 2.x and say so in the commit body.

## 2. Draft check and notify

- [x] 2.1 `bin/orca-lc` `pane_draft <pane>` → `draft` | `empty` | `unrecognized` (design.md "Detecting a draft").
- [ ] 2.2 `cmd_notify`: the three paths and their output lines (design.md "notify").
- [ ] 2.3 Session queue write: key, file fields, `leak_guard` (design.md "Session queue").

## 3. Deliverer

- [ ] 3.1 `orca-lc notify --deliver <file>`: the loop, claim by `mv`, archive, timeout (design.md "Deliverer").
- [ ] 3.2 `notifyQueueTimeoutMin` read with default 60, `0` no limit.

## 4. Draining

- [ ] 4.1 `cmd_inbox read` (no ticket argument) also drains the own session queue; `orca-lc context` shows it.
- [ ] 4.2 `orca-lc tidy` prunes the session queues' `archive/`.

## 5. Docs and gate

- [ ] 5.1 `docs/daily-use.md` (notify line), `skills/orca/SKILL.md` (Identity, peers, messages), `orca-lc help`: notify queues while the user is typing and prints which path it took.
- [ ] 5.2 `README.md` config table and `orca.example.json`: `notifyQueueTimeoutMin`.
- [ ] 5.3 Run `orca-lc gate`; it passes.
