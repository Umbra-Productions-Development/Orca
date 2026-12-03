## Context

`cfg '<filter>'` prints `jq -r` output, one array element per line, or the default when empty. Three loops consume `envFiles` and `linkPaths` through an unquoted `$(...)`:

- `wt_link`: `for p in $(cfg '.linkPaths[]')`, called from `worktree up`.
- `worktree up`: `for e in $(cfg '.envFiles[]'); do [ -e "$dir/$e" ] || { [ -f "$main/$e" ] && cp "$main/$e" "$dir/$e"; }; done`.
- `worktree down`: `for p in $(cfg '.linkPaths[]'); do [ -L "$dir/$p" ] && rm -f "$dir/$p"; done`.

The loop bodies already quote `$p` and `$e`; only the iteration is wrong.

## Fix

Each loop becomes

```bash
while IFS= read -r p; do [ -n "$p" ] || continue; …; done < <(cfg '.linkPaths[]')
```

with the same body as today (`e` and `.envFiles[]` for the env loop). `IFS=` keeps leading and trailing spaces, `-r` keeps backslashes, and nothing is glob-expanded because the entry is never an unquoted word. `[ -n "$p" ] || continue` skips an empty entry, which would otherwise name the directory itself (`$main/`).

A loop body that reads stdin would swallow the remaining entries; none of the three does (`ln`, `cp`, `rm`, `mkdir` and `echo` do not read stdin), so no `</dev/null` is needed.

`down`'s one-liner may be split across lines for readability; its behaviour is otherwise unchanged.

`README.md`'s config table rows for `envFiles` and `linkPaths` add: "Literal paths relative to the repository root; no patterns."

## Tests

In `tests/worktree.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). One fixture: `new_repo` with config `{"project":"p","gate":"true","envFiles":["my app.env","*.env"],"linkPaths":["my dir/conf","*.local"]}`. In the main checkout, untracked: `my app.env`, a file literally named `*.env`, a decoy `x.env`, `my dir/conf`, a file literally named `*.local`, and a decoy `x.local`. `orca-lc worktree up` runs from the main checkout, so the old glob expansion reaches the decoys.

1. **space, up**: the worktree holds a copy of `my app.env` and a symlink `my dir/conf` to the main checkout's `my dir/conf` (the link assert is skipped where `ln -s` copies, as the existing linkPaths case does).
2. **glob, up**: the worktree holds `*.env` and the `*.local` link, and neither `x.env` nor `x.local`.
3. **down**: the worktree is locked (`git worktree lock`, as the `.orca` case does) so `git worktree remove --force` keeps it; after `worktree down --force`, `my dir/conf` and `*.local` are gone from it, and the copied `my app.env` stays.

Cases 1 to 3 fail before the fix and pass after it.

## Decisions

- An entry is a literal path; `*` and other glob characters are not patterns, and the README says so — user (delegated: recommended option).
- The three loops are rewritten in place with `while IFS= read -r`, with no new helper: a helper would still need a loop at each call site — user (delegated: recommended option).
- An empty entry is skipped — user (delegated: recommended option).
- `ports_for`'s loop over `ports` stays out of scope: port names become variable names and cannot hold a space — user (delegated: recommended option).
- Entries holding a newline are not supported and not tested — user (delegated: recommended option).
- One change, one PR, a spec delta on `worktree-stack`, tests in `tests/worktree.test.sh` — user (delegated: recommended option).

## Risks

- A config using a glob in `envFiles` or `linkPaths` silently stops matching. That use was undocumented and depended on the working directory; the README line makes the rule explicit.
