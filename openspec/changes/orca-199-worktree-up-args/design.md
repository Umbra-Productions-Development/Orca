## Context

`cmd_worktree` (`bin/orca-lc`) today:

- `up`: `need ticket "$1"`, `branch="${2:-}"`, a separate `for a in "$@"` loop sets `stack=1` on `--stack`, and `[ "$branch" != --stack ] || branch=<ticket>/work`. A flag other than `--stack` in position 2 becomes the branch; a branch after `--stack` is never read.
- `down`: `need ticket "$1"`, `force=1` only when `$2` is `--force`. Anything else in any position is ignored.

The file runs under `set -uo pipefail` and must stay bash 3.2-compatible (macOS); expanding an empty array under `set -u` fails there.

`-h`/`--help` anywhere in the arguments is caught by the dispatcher before `cmd_worktree` runs (`tests/help.test.sh` covers `worktree up T-1 br --help`), so the new parsing never sees them.

## Parsing

One loop over `"$@"` per subcommand, plain scalars, no arrays:

- `up`: `--stack` sets `stack=1` (repeats are harmless); any other word starting with `-` is `usage "worktree up: unknown flag '<word>'"`; otherwise a counter `n` of the words taken so far decides: the first word is `t`, the second `branch`, any later one `usage "worktree up: unexpected argument '<word>'"`. The counter, not an emptiness test, places a word, so an empty word still takes its slot: `up "" feat/x` leaves `t` empty and fails `need ticket` instead of making `feat/x` the ticket (PR #297 code review, suggestion on the empty ticket word).
- `down`: same, with `--force` setting `force=1` and one slot, `t`; a second word, empty or not, is `usage "worktree down: unexpected argument '<word>'"`.
- After the loop, `need ticket "$t"` as today, then the existing uppercase/default-branch logic unchanged (`branch` defaults to `$(tkey "$t")/work` when empty).

`usage` exits 2 and prints the full usage, as `leak-check`'s `unknown flag` does. Every refusal happens before `main_root`, `stack_check`, the fetch or any `git worktree add`, so nothing is created. A word starting with `-` can never be a branch (git refuses such names), so refusing all of them loses nothing.

## Tests

In `tests/worktree.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`). Each uses a repo with a working `stackUp` (the `stack_repo` helper there) and a local branch made beforehand:

1. `worktree up A-1 --stack feat/a`: exit 0, output has `on feat/a` and `stack up`; `git -C "$d/A-1" branch --show-current` is `feat/a`. Fails on main today (lands on `a-1/work`).
2. `worktree up A-2 feat/b --stack`: same assertions for `feat/b` (guards the order that works today).
3. `worktree up A-3 --bogus`: exit 2, output has `unknown flag '--bogus'`, no `$d/A-3`, no branch `a-3/work`.
4. `worktree up A-4 br extra`: exit 2, output has `unexpected argument 'extra'`, no `$d/A-4`.
5. `worktree down` after `up A-1`: `down A-1 --forc` exits 2 with `unknown flag '--forc'` and `$d/A-1` still exists; `down --force A-1` exits 0 and `$d/A-1` is gone.
6. `worktree up "" feat/b`: exit 2, output has `missing <ticket>`, no worktree created.
7. `worktree down A-1 extra`: exit 2, output has `unexpected argument 'extra'`, `$d/A-1` still exists.
8. `worktree up --stack A-5 feat/c`: exit 0, output has `on feat/c` and `stack up`; `git -C "$d/A-5" branch --show-current` is `feat/c` (`--stack` in first position; PR #297 code review, suggestion on flag positions).

## Decisions

- Flags may appear in any position, before or after the ticket and branch; the first non-flag word is the ticket, the second the branch — decided by: user (delegated: recommended option).
- Any word starting with `-` other than the subcommand's own flag is refused with `usage` (exit 2), before anything is fetched or created — decided by: user (delegated: recommended option).
- A positional word past the ticket and branch (`up`) or past the ticket (`down`) is refused the same way, not ignored — decided by: user (delegated: recommended option).
- `worktree down` gets the same parsing in this change (`--force` anywhere, unknown flag and extra word refused): same function, same defect — decided by: user (delegated: recommended option).
- A bare word takes its slot by position even when empty (a counter, not an emptiness test), so `up "" feat/x` fails `missing <ticket>` — decided by: PR #297 code review (suggestion), accepted by the orchestrator.
- No `--` end-of-options marker; a repeated flag is accepted — decided by: user (delegated: recommended option).
- Parsing uses scalars, not arrays, for bash 3.2 under `set -u` — decided by: user (delegated: recommended option).
- Spec delta under `worktree-stack` (the capability orca-64 opened for `worktree up/down`); no README, docs or usage-line change — decided by: user (delegated: recommended option).
- One change, one PR — decided by: user (delegated: recommended option).

## Risks

- A script that relied on `down` ignoring extra words (`down T --force something`) now gets exit 2. None in this repo: the only callers are tests and printed hints (`orca-lc worktree down $t --force`), which stay valid.
