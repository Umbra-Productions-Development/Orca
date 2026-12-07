## Context

`cfg '<filter>'` prints `jq -r` output, one array element per line, or the default when empty. Three loops consume `envFiles` and `linkPaths` through an unquoted `$(...)`:

- `wt_link`: `for p in $(cfg '.linkPaths[]')`, called from `worktree up`.
- `worktree up`: `for e in $(cfg '.envFiles[]'); do [ -e "$dir/$e" ] || { [ -f "$main/$e" ] && cp "$main/$e" "$dir/$e"; }; done`.
- `worktree down`: `for p in $(cfg '.linkPaths[]'); do [ -L "$dir/$p" ] && rm -f "$dir/$p"; done`.

The loop bodies already quote `$p` and `$e`; only the iteration is wrong.

## Fix

A shared reader, defined next to `cfg`, holds the iteration's one rule, the empty-entry skip:

```bash
# A list config key's entries, one per line, empty entries skipped. Read it with
# `while IFS= read -r x; do …; done < <(cfg_list <key>)`, never an unquoted $(...).
cfg_list() { local e; while IFS= read -r e; do [ -n "$e" ] || continue; printf '%s\n' "$e"; done < <(cfg ".$1[]"); }
```

Each loop becomes

```bash
while IFS= read -r p; do …; done < <(cfg_list linkPaths)
```

with the same body as before the helper (`e` and `envFiles` for the env loop), and without its own `[ -n "$p" ] || continue`. `IFS=` keeps leading and trailing spaces, `-r` keeps backslashes, and nothing is glob-expanded because the entry is never an unquoted word. The skip lives in `cfg_list`: an empty entry would otherwise name the directory itself (`$main/`), and `wt_link` would print its "is a real file" note for it.

The read loop stays at each call site: the three bodies differ, and a callback form (`cfg_each <key> <function>`) would turn each body into a named function for one use. `cfg_list` takes the key name, not a jq filter, so a call site cannot drop the `[]`.

A loop body that reads stdin would swallow the remaining entries; none of the three does (`ln`, `cp`, `rm`, `mkdir` and `echo` do not read stdin), so no `</dev/null` is needed.

`down`'s one-liner may be split across lines for readability; its behaviour is otherwise unchanged.

`README.md`'s config table rows for `envFiles` and `linkPaths` add: "Literal paths relative to the repository root; no patterns."

## Tests

In `tests/worktree.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). One fixture: `new_repo` with config `{"project":"p","gate":"true","envFiles":["my app.env","","*.env"],"linkPaths":["my dir/conf","","*.local"]}` (the empty entries are case 5's). In the main checkout, untracked: `my app.env`, a file literally named `*.env`, a decoy `x.env`, `my dir/conf`, a file literally named `*.local`, and a decoy `x.local`. `orca-lc worktree up` runs from the main checkout, so the old glob expansion reaches the decoys.

1. **space, up**: the worktree holds a copy of `my app.env` and a symlink `my dir/conf` to the main checkout's `my dir/conf` (the link assert is skipped where `ln -s` copies, as the existing linkPaths case does).
2. **glob, up**: the worktree holds `*.env` and the `*.local` link, and neither `x.env` nor `x.local`.
3. **down**: the worktree is locked (`git worktree lock`, as the `.orca` case does) so `git worktree remove --force` keeps it; after `worktree down --force`, `my dir/conf` and `*.local` are gone from it, and the copied `my app.env` stays.

4. **down keeps the copies**: after case 3's `down`, the copied file literally named `*.env` also stays, as the scenario "Down removes a link with a space" says of the copied env files.
5. **empty entry**: the fixture's lists carry an empty entry between the others, `"envFiles":["my app.env","","*.env"]` and `"linkPaths":["my dir/conf","","*.local"]`. `up`'s output holds no "is a real file" note (the empty `linkPaths` entry would name the worktree root), and the entries after the empty one are still copied and linked (cases 1 and 2 already check them). `down` still removes `*.local`, the entry after the empty one (case 3).

Cases 1 to 3 fail before the fix and pass after it. Case 5's note assert fails without the empty-entry skip.

## Decisions

- An entry is a literal path; `*` and other glob characters are not patterns, and the README says so — user (delegated: recommended option).
- ~~The three loops are rewritten in place with `while IFS= read -r`, with no new helper: a helper would still need a loop at each call site — user (delegated: recommended option).~~ Superseded by the next line.
- A shared reader `cfg_list <key>` prints a list key's entries with empty ones skipped; `wt_link`, the `up` envFiles copy and the `down` linkPaths removal read it with `while IFS= read -r`, bodies unchanged. The read loop stays at each call site because the bodies differ — user (apply the code review's suggestions, orca-complexity finding on the ORCA-240 review).
- The down test also asserts the copied `*.env` stays — user (apply the code review's suggestions, orca-spec finding on the ORCA-240 review).
- An empty `envFiles` and `linkPaths` entry is tested, in the same fixture — user (apply the code review's suggestions, orca-verifier finding on the ORCA-240 review).
- An empty entry is skipped — user (delegated: recommended option).
- `ports_for`'s loop over `ports` stays out of scope: port names become variable names and cannot hold a space — user (delegated: recommended option).
- Entries holding a newline are not supported and not tested — user (delegated: recommended option).
- One change, one PR, a spec delta on `worktree-stack`, tests in `tests/worktree.test.sh` — user (delegated: recommended option).

## Risks

- A config using a glob in `envFiles` or `linkPaths` silently stops matching. That use was undocumented and depended on the working directory; the README line makes the rule explicit.
