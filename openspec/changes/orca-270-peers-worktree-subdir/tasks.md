## 1. Matching

- [x] 1.1 `bin/orca-lc` `agents_json`: keep an agent whose cwd equals a worktree root or starts with `root + "/"`; take the longest matching root (design.md "Matching").
- [x] 1.2 Set `dir` to the matched root's basename; keep `cwd` as the agent's cwd (design.md "Output").

## 2. Tests

- [x] 2.1 New `tests/peers.test.sh` with the fixture and six cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 2.2 Confirm cases 1, 3, 4 and 5 fail before 1.x and pass after.

## 3. Docs

- [x] 3.1 `docs/daily-use.md` (the `orca-lc peers` line) and `skills/orca/SKILL.md` ("Identity, peers, messages"): a peer is a session whose cwd is any worktree of the repo or a directory under one.

## 4. Review follow-ups

- [x] 4.1 `bin/orca-lc` `agents_json`: move the root match into a named jq `def root($wts)`; same records, `dir` and `cwd`.
- [x] 4.2 `tests/peers.test.sh`: one helper for the three notify cases (clear log, notify from `$main`, check rc and log); every assertion kept.
