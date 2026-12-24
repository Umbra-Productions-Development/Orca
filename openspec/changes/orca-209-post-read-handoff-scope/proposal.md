## Why

The post-read hook is installed globally and archives any file whose path matches `*/handoffs/*.md` (`hooks/post-read.sh`, the `*/handoffs/*.md)` case). It never checks that the file is a handoff under an Orca repo's `sharedDir`, and `orca-lc handoff consume` moves whatever path it is given. Reading an ordinary project file such as `docs/handoffs/guide.md` renames it to `docs/handoffs/archive/handoff-<date>.md`, in a non-Orca repo or in an Orca repo outside `.orca` (issue #209). Reproduced on main at the ticket base: a scratch non-Orca repo's `docs/handoffs/guide.md` was moved to `docs/handoffs/archive/handoff-2026-12-02-142545.md` by one hook run.

## What Changes

- `orca-lc handoff consume <file>` refuses, with exit 1 and nothing moved, a file that is not a direct child of `<sharedDir>/handoffs/<ticket>/` (compared as physical paths) or whose front matter has no `role:`. Every caller gets the check, not only the hook.
- `hooks/post-read.sh` runs `consume` first from the session `cwd`, so `consumed-by:` carries the reader's own id (`me` reads the identity from the current directory's git dir, which for a linked worktree is the worktree's, not the main checkout's that holds `.orca`); when that is refused, once more from the read file's own directory, so a handoff read from a non-Orca or unrelated `cwd` is still consumed under its own repo's `sharedDir`. Since `consume` checks the location itself, the `cwd` attempt cannot archive a file outside that repo's `sharedDir`. A refusal stays silent, as a failed consume is today.
- Tests: `tests/hook-post-read.test.sh` and `tests/handoff.test.sh` cover the refused and the still-consumed cases, and a reader in a linked worktree whose id lands in `consumed-by:`. The hook test's temp dirs come from `temp_dir` in `tests/lib.sh` (the rule from #350).

## Impact

- Code: `bin/orca-lc` (`cmd_handoff consume`), `hooks/post-read.sh`. Tests: `tests/hook-post-read.test.sh`, `tests/handoff.test.sh`.
- Existing callers `handoff write`, `handoff read` and `role start --new` only pass files under `<sharedDir>/handoffs/<ticket>/` written with front matter, so they are unaffected. `tidy` changes: it runs each consume in a subshell and continues past a refused file, so one file that is not a handoff no longer stops it archiving the rest (design.md "Change").
- Out of scope: Windows backslash paths not matching at all (#74, the opposite under-matching).
