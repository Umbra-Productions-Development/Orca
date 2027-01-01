## Why

`orca-lc worktree up <ticket> --stack <branch>` creates `<ticket>/work` instead of `<branch>` and says nothing (issue #199). `cmd_worktree` `up` takes the branch from `$2` only and scans for `--stack` separately, so when `--stack` sits in the second position the branch falls back to the default. Any other flag in that position is taken as the branch name: `worktree up abc-8 --bogus` hands `--bogus` to `git worktree add`, which fails with git's own usage text. Reproduced on main at the propose step with both commands.

`worktree down` has the same shape: it reads `--force` only as `$2`, so `down T --forc` ignores the typo and `down --force T` takes `--force` as the ticket.

## What Changes

- `worktree up` parses its arguments in one loop: `--stack` may appear in any position; the first word that is not a flag is the ticket, the second the branch.
- `worktree down` parses the same way, with `--force` as its one flag.
- Both refuse, with the usage text and exit 2, before fetching or creating anything: an unknown word starting with `-`, and a positional word past those they take (`up`: ticket and branch; `down`: ticket).
- New cases in `tests/worktree.test.sh` for both flag orders, an unknown flag and an extra word.

## Capabilities

### Modified Capabilities

- `worktree-stack`: adds the argument rules of `worktree up` and `worktree down`.

## Impact

- Code: `bin/orca-lc` `cmd_worktree` (`up` and `down` argument handling only). Tests: `tests/worktree.test.sh`.
- No new command, flag or config key. The usage line `worktree up <ticket> [branch] [--stack] | down <ticket> [--force]` already describes the accepted forms; README and `docs/daily-use.md` examples stay valid.
- `-h`/`--help` keep working: the dispatcher handles them before `cmd_worktree` runs.
