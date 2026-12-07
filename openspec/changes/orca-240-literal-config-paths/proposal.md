## Why

`orca-lc worktree up` and `down` iterate `envFiles` and `linkPaths` with `for x in $(cfg '.envFiles[]')` and `for p in $(cfg '.linkPaths[]')` (bin/orca-lc, `wt_link`, `cmd_worktree` `up` and `down`). The unquoted substitution is word-split and glob-expanded (issue #240):

- An entry holding a space, such as `config/My App.env`, becomes `config/My` and `App.env`. Neither exists, so the entry is skipped without a word: the env file is not copied, the link is not made, and `down` does not remove it.
- An entry holding a glob character, such as `*.local`, is expanded against the directory the command runs in, not the main checkout, so what is copied or linked depends on where `orca-lc` was started.

Reproduced on main at the change's base: `for e in $(jq -r '.envFiles[]' …)` over `["config/My App.env","*.local"]` yields `config/My`, `App.env`, and every `*.local` file in the current directory.

## What Changes

- A new reader `cfg_list <key>` prints a list key's entries one per line. The three loops read them with `while IFS= read -r … done < <(cfg_list …)`, quoted throughout, so each entry is one literal path: no word splitting, no glob expansion.
- An empty entry is skipped, in `cfg_list`.
- `README.md` says `envFiles` and `linkPaths` entries are literal paths relative to the repository root, with no patterns.
- `tests/worktree.test.sh` covers an entry with a space, an entry holding `*`, and an empty entry, for both keys, through `up` and `down`.

## Impact

- Code: `bin/orca-lc` (the new `cfg_list` helper, `wt_link`, `cmd_worktree` `up` and `down`). Tests: `tests/worktree.test.sh`. Docs: `README.md` config table.
- No command, flag or config key changes. A config that relied on a glob in `envFiles` or `linkPaths` stops matching anything; that behaviour depended on the working directory and was never documented.
- Out of scope: `ports_for`'s `for p in $(cfg '.ports[]')` (port names become environment variable names, which cannot hold a space); entries holding a newline (`jq -r` cannot carry one through a line-based read); Windows linking (#76).
