# Design: worktree paths with spaces

## Context

Established facts (main at b407e0e):

- `repo_wts()` (`bin/orca-lc:412`): `git worktree list --porcelain | awk '/^worktree /{print $2}' | jq -R . | jq -s .`. awk's default field split cuts the path at its first space.
- `agents_json()` (`bin/orca-lc:413`) passes that list to jq as `$wts` and keeps herdr agents with `.cwd as $c | $wts | index($c)`, so a cut path matches no agent's `cwd`.
- `cmd_peers` and `resolve_target` read only `agents_json`; `cmd_notify` and every other targeting command go through `resolve_target`.
- A search of `bin/` and `hooks/` for `worktree list` and `^worktree` finds `repo_wts` and the test-lock loop in `hooks/stop.sh`, which reads each line with `${line#worktree }` and so already keeps the whole path (per the PR #292 review). `wt_ws` (`bin/orca-lc:548`) reads `herdr workspace list` JSON, not git output, and `root`, `main_root`, `gitdir` use `git rev-parse`, which prints the whole path.
- Checked in a scratch repo `.../my repo.XXXX` with a worktree `.../my wt` on git 2.56.1: `sed -n 's/^worktree //p'` yields both full paths; the current awk yields `.../my`.
- `git worktree list --porcelain` quotes nothing: it prints every path raw, spaces, quotes and backslashes included. A path with a newline therefore splits its record (`worktree .../a` followed by a line `b`, checked on git 2.56.1, per the PR #292 review); `-z` avoids that but needs git 2.36.

## Change

- `repo_wts() { git worktree list --porcelain | sed -n 's/^worktree //p' | jq -R . | jq -s .; }`

## Tests

New file `tests/worktree-path-space.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`), run by `tests/run.sh` like the others:

- `$tmp/my projects/main` holds a repo with `.orca/config.json` (`ticketPattern` `ABC-[0-9]+`) and a worktree `$tmp/my projects/ABC-1`.
- A fake `herdr` on `PATH` (`HERDR_ENV=1`): `agent list` returns two agents, `abc1-orchestrator` with `cwd` the main checkout and `abc1-propose` with `cwd` the worktree, each with a session id; `agent prompt` logs its target.
- `orca-lc peers` run from the main checkout lists both names.
- `orca-lc notify abc1-propose "x"` prints `sent to` and the fake herdr logs a prompt to `abc1-propose`.
- `orca-lc notify ABC-1 --role propose "x"` does the same.
- The test fails on main (peers lists nothing, notify finds no target) and passes with the change.

## Decisions

- Read the path with `sed -n 's/^worktree //p'`, not `awk '{print substr($0, 10)}'`: the prefix is named instead of counted — decided by: user (delegated: recommended option).
- No `-z` / NUL-separated parsing: newline paths are out of scope, and `-z` would raise the git floor to 2.36 for a case the issue does not raise — decided by: user (delegated: recommended option).
- Fix only `repo_wts`, the one parser of `git worktree list` output that cuts the path (`hooks/stop.sh` parses it too but keeps the whole path, per the PR #292 review); a wider audit of unquoted repo-path expansions is not part of this ticket — decided by: user (delegated: recommended option).
- The test is a new file with its own small herdr stub rather than a case in `tests/role-sessions.test.sh`, whose stub fixes `wt` to a path without a space — decided by: user (delegated: recommended option).
- The test covers both the main checkout and a linked worktree under the spaced directory, and notify by name and by ticket with `--role`, matching the issue's "peers, notify and role targeting" — decided by: user (delegated: recommended option).

## Risks

- None for paths without a space: `sed` and awk print the same line there.
