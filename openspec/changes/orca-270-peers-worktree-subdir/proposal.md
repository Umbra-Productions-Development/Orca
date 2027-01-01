## Why

`agents_json` in `bin/orca-lc` keeps a herdr agent only when its cwd is exactly one of the repo's worktree roots (`$wts | index($c)`). A session started in a subdirectory of a worktree, such as `<worktree>/docs`, is dropped. `orca-lc peers` does not list it, and `orca-lc notify` cannot reach it by session-id prefix, name, pane or ticket (issue #270, reproduced on `b407e0e`). Fixing only the filter is not enough. `agents_json` sets `dir` to the last part of the cwd (`docs`), and `resolve_target` finds a ticket's sessions by `dir`. So `notify <ticket> --role <role>` would still miss the session.

## What Changes

- A session is a peer when its cwd is a worktree root or a path under one, matched on a `/` boundary: `<root>/docs` matches, `<root>-stable` does not.
- When several roots match (a worktree nested inside another checkout), the longest root wins.
- `dir` is the basename of the matched worktree root, not of the cwd. So `peers` shows the worktree, and ticket targeting finds subdirectory sessions. `cwd` stays the session's real cwd.
- New `tests/peers.test.sh`; `docs/daily-use.md` and `skills/orca/SKILL.md` say a peer's cwd may be any directory under a worktree.

## Impact

- Code: `bin/orca-lc` (`agents_json`, and the `peers` line of the `orca-lc help` usage text). Its callers (`cmd_peers`, `resolve_target`, and through it `cmd_notify` and `role owner`) need no change.
- Behaviour: sessions in worktree subdirectories appear in `peers` and are reachable by `notify`. Nothing that matched before stops matching. No command, flag or config key changes.
- Out of scope: #257 (notify to a pane id whose session belongs to another repo or has no orca identity); symlinked or otherwise non-canonical cwd paths (compared as strings, as today).
