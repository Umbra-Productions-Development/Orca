## Why

`orca-lc peers`, `orca-lc notify` and every target lookup find no session when the repository path contains a space (issue #238). `repo_wts` in `bin/orca-lc` reads worktree paths with `git worktree list --porcelain | awk '/^worktree /{print $2}'`, which keeps only the first space-separated field: `worktree /home/u/my projects/Orca` yields `/home/u/my`. `agents_json` keeps only herdr agents whose `cwd` is in that list, so it keeps none, and `peers`, `notify` and `resolve_target` see an empty board. Paths with spaces are common on macOS (iCloud "Mobile Documents") and in home directories with spaces. Reproduced on main at b407e0e with a scratch repo at `.../my repo.XXXX`: the awk prints `.../my`.

## What Changes

- `repo_wts` in `bin/orca-lc` takes the whole path after `worktree ` from the porcelain output (`sed -n 's/^worktree //p'`), with no field split.
- A new test, `tests/worktree-path-space.test.sh`, puts a main checkout and a worktree under a directory with a space and checks that `peers` lists a session in each and that `notify` reaches one by name and by ticket with `--role`.

## Impact

- Code: `bin/orca-lc` (`repo_wts`, one line). Tests: one new test file. No docs change: the README never said spaces were unsupported.
- `repo_wts` is the only place in `bin/orca-lc` that parses `git worktree list` output; `hooks/stop.sh` parses it too, with `${line#worktree }`, which already keeps the whole path (per the PR #292 review). Every other path comes from `git rev-parse`, which returns the whole path.
- `peers`, `notify`, and every `resolve_target` caller (notify by session id, name, pane, or ticket with `--role`) work again for such repos; nothing changes for paths without a space.
- Out of scope: paths containing a newline (porcelain prints the path raw, so the newline splits the record; `-z` would be needed); a wider audit of word splitting on the repo path elsewhere.
