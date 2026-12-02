# Design: testGlob matches the repo-relative path

## Context

Established facts (main at the start of this change):

- `test_lock` in the Edit|Write|MultiEdit branch of `hooks/pretool.sh` builds `m`, the physical path of the edited file: `textpath`, then the `readlink -f` target of a symlinked file or `abspath "$p" "$win"`, falling back to `p` when a `cd` fails. `anc` is the nearest existing ancestor of `m`'s directory and `froot=$(orca_root "$anc")`.
- It blocks when `grep -qE "$glob" <<<"$m"` matches and the marker `$(git -C "$anc" rev-parse --absolute-git-dir)/orca-allow-test-edits` is missing. `m` is absolute, so every directory above the repo takes part in the match.
- Reproduced on main: repo at `<scratch>/tests/myrepo`, `testGlob` `[/\\]tests[/\\]`, no marker. An Edit of `<scratch>/tests/myrepo/src/a.sh` exits 2 with `test file edit blocked`.
- `orca_root` uses `git rev-parse --show-toplevel`, which prints the physical top level: through a symlinked dir `w -> …/tests/myrepo`, `git -C w/src rev-parse --show-toplevel` printed `…/tests/myrepo`. On Git Bash it prints `C:/…`, while `m` reads `/c/…`, so `froot` must go through `abspath "$froot" "$win"` before it is compared with `m`.
- Globs in use: this repo's `[/\\]tests[/\\]`; `init_langs` defaults such as `(^|[/\\])(tests?|__tests__|spec)[/\\]|…`, `(^|[/\\])test_[^/\\]*\.py$`, `(^|[/\\])tests[/\\].*\.rs$`, `\.test\.tsx?$`; `orca.example.json`'s `\.test\.tsx?$`.

## The match

After `froot` and `glob` are read, and only when `glob` is set:

1. `abspath "$froot" "$win"`; on success `rp=$ap`, else `rp=$froot`.
2. When `m` starts with `$rp/`, `rel=${m#"$rp/"}` and the candidates are `rel` and `/rel`. Otherwise the only candidate is `m` (fail closed: main's behaviour).
3. The file is a test when `glob` matches any candidate (`grep -qE`). The block condition is otherwise unchanged: a test, and no marker.

Why both `rel` and `/rel`: `[/\\]tests[/\\]` needs a separator before `tests`, which `rel` (`tests/x.sh`) lacks, so matching `rel` alone would silently unlock a repo's top-level `tests/`. `/rel` alone would leave `^tests/` unmatched. With both, `^tests/`, `(^|[/\\])tests[/\\]` and `[/\\]tests[/\\]` all catch `tests/x.sh` and none sees a directory above the repo. A glob that matches only because of the extra `/` (for example `^/`) is the config author's choice.

`m` is physical and `rp` is physical, so a file reached through a symlinked directory or file is judged relative to the repo its target lives in, the repo whose lock and glob are already used. The `..`, `~`, Windows drive and `\` handling of orca-115 is untouched; on Windows `rel` has only `/` separators.

The comment above the `testGlob` match (`# testGlob always matches the physical path m …`) is reworded to say it matches the path relative to the file's Orca root.

## Docs

README `testGlob` row: "Regex for test file paths, guarded by the test lock. Matched against the edited file's path relative to the root of the worktree that holds it, links resolved, with and without a leading `/`, so `^tests/`, `[/\\]tests[/\\]` and `\.test\.ts$` all work and directories above the repo never count. Use `/` or `[/\\]` for separators." `bin/orca-lc`'s `init_langs` comment is checked; its globs already work on a relative path and stay as they are.

## Tests

New `tests/pretool-edit-lock-root.test.sh`, run by `tests/run.sh` like the others. It builds an Orca repo with `new_repo`'s config shape under a parent directory named `tests/`, with no marker (locked). Payloads `{tool_name, cwd, tool_input:{file_path}}` as in `tests/pretool-edit-lock-worktree.test.sh`. `testGlob` is `[/\\]tests[/\\]` unless stated.

- Repo at `$T/tests/proj`: Edit, Write and MultiEdit of `src/a.sh` exit 0; of `tests/x.sh` exit 2.
- Relative `file_path` `src/a.sh` with cwd the repo: 0; relative `tests/x.sh`: 2.
- Link `w -> $T/tests/proj`: `w/src/a.sh` exits 0; `w/tests/x.sh` exits 2.
- Linked worktree at `$T/tests/wt` of that repo, no marker in it: `src/a.sh` 0; `tests/x.sh` 2.
- `testGlob` `^tests/`: `tests/x.sh` 2; `src/tests/x.sh` 0.
- `init_langs`' language-free default glob (read from `orca-lc init` or copied verbatim), repo under `$T/spec/proj`: `src/a.sh` 0; `tests/x.sh` 2.
- With `orca-lc test-lock on` in the repo, `tests/x.sh` exits 0.

The fail-closed branch (step 2's `m` fallback) needs a failing `cd` inside `abspath`, which the suite cannot set up portably (root ignores permissions); it is covered by review, not a test.

`tests/pretool-edit-lock-worktree.test.sh` and `tests/pretool-edit-lock.test.sh` keep passing unchanged: their repos live in `mktemp -d` dirs with no `tests` component, and the `\` cases resolve to the same `rel` results.

## Decisions

- Match `testGlob` against the path relative to the Orca root that holds the file (`froot`, the file's worktree top), both made physical — decided by: user (delegated: recommended option). It fixes #141 and the four same-family Risks in orca-115's design.md.
- Try both `rel` and `/rel`, a test when either matches — decided by: user (delegated: recommended option). Existing `[/\\]tests[/\\]` globs, this repo's included, keep guarding a top-level `tests/`; `^tests/` starts working.
- When `m` is not under `froot`'s physical form, match the whole `m` as on main — decided by: user (delegated: recommended option). A lock fails closed.
- Globs written with `\` separators on Windows stay out of scope; `rel` uses `/` only and README says to write `/` or `[/\\]` — decided by: user (delegated: recommended option).
- Tests go in a new file `tests/pretool-edit-lock-root.test.sh` rather than extending the worktree test — decided by: user (delegated: recommended option).

## Risks

- A glob that relied on a directory above the repo (deliberately matching the clone location) stops matching. No known config does this.
- On a case-insensitive filesystem, a `cd -P` path whose case differs from git's top level fails the prefix test and falls back to the whole path: main's behaviour, so the #141 symptom can remain there.
