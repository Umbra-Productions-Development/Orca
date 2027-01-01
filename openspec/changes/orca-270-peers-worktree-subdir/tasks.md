## 1. Matching

- [x] 1.1 `bin/orca-lc` `agents_json`: keep an agent whose cwd equals a worktree root or starts with `root + "/"`; take the longest matching root (design.md "Matching").
- [x] 1.2 Set `dir` to the matched root's basename; keep `cwd` as the agent's cwd (design.md "Output").

## 2. Tests

- [x] 2.1 New `tests/peers.test.sh` with the fixture and the cases in design.md "Tests" (`orca-lc test-lock on`, reason in the commit body, `test-lock off`).
- [x] 2.2 Confirm cases 1 and 3 to 12 of design.md "Tests" fail before 1.x and pass after; case 2 passes before and after.

## 3. Docs

- [x] 3.1 `docs/daily-use.md` (the `orca-lc peers` line) and `skills/orca/SKILL.md` ("Identity, peers, messages"): a peer is a session whose cwd is any worktree of the repo or a directory under one.

## 4. Review follow-ups

- [x] 4.1 `bin/orca-lc` `agents_json`: move the root match into a named jq `def root:` (reading the global `$wts`, task 7.4); same records, `dir` and `cwd`.
- [x] 4.2 `tests/peers.test.sh`: one helper for the three notify cases (clear log, notify from `$main`, check rc and log); every assertion kept.

## 5. Second review follow-ups

- [x] 5.1 `tests/peers.test.sh`: the notify-by-role and session-id cases assert the `sent to` line shows the subdirectory cwd.
- [x] 5.2 `bin/orca-lc` help: the `peers` line says a session in a worktree or a directory under one.
- [x] 5.3 `tests/peers.test.sh`: `orca-lc role owner` names the owner session that sits in a worktree subdirectory.
- [x] 5.4 `tests/peers.test.sh`: `orca-lc context`'s peers section lists a subdirectory session with its worktree dir.
- [x] 5.5 `tests/peers.test.sh`: a ticket with several sessions and a recorded owner prompts the owner; a blocked peer in a worktree subdirectory is refused and named with its worktree dir.

## 6. Third review follow-ups

- [x] 6.1 `design.md` "Tests": the agents table and cases match `tests/peers.test.sh` (blocked `abc10-propose`, role owner, context, recorded owner, blocked peer); case 6 also fails before the fix.
- [x] 6.2 `proposal.md` Impact: name the `peers` help line in `bin/orca-lc`.
- [x] 6.3 `bin/orca-lc` `agents_json`: drop the `$c != ""` guard in `root`; no root is "" and "" starts with no `root + "/"`.
- [x] 6.4 `tests/peers.test.sh`: say where `$o` is set and read, so the notify_case output hand-back is easy to follow.

## 7. Fourth review follow-ups

- [x] 7.1 `tests/peers.test.sh`: notify by name (`abc1-propose`) and by pane id (`p2`) each prompt `abc1-propose` (design.md "Tests" cases 6 and 7).
- [x] 7.2 `tests/peers.test.sh`: the guard line is the first line that is neither blank nor a comment, and the temp dir comes from `temp_dir`, after rebasing onto `main`.
- [x] 7.3 `bin/orca-lc` `agents_json`: read each worktree path as the whole rest of its `worktree ` line, so a path with spaces is one root; satisfied by main's read from PR #292, kept through the rebase.
- [x] 7.4 `bin/orca-lc` `agents_json`: `def root:` reads the global `$wts` instead of taking it as a parameter.
- [x] 7.5 `tests/peers.test.sh`: a worktree whose path contains a space (`$tmp/ABC-3 wip`, session `abc3-apply`) is listed with dir `ABC-3 wip` (design.md "Tests" case 13); it fails with the old `awk '{print $2}'` read and passes with the whole-line read of 7.3.
