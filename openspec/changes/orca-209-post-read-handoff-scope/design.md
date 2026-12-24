# Design: consume only real handoffs

## Context

Established facts:

- `hooks/post-read.sh` matches `*/handoffs/*/archive/*` (skip) then `*/handoffs/*.md`, skips the writer's own read, `cd`s into the hook's `cwd` and runs `orca-lc handoff consume "$f"`, printing `additionalContext` only when consume succeeds.
- `cmd_handoff consume` (`bin/orca-lc`) skips `*/archive/*`, requires the file to exist, reads `role:` and `written:` with `fm`, stamps `consumed-by:` and moves the file to `$(dirname "$f")/archive`. It checks neither location nor front matter.
- `consume` stamps `consumed-by: $(me id)`; `me` reads `$(gitdir)/orca-session-<pane>.json`, so the stamped id depends on the current directory's git dir. A linked worktree's session identity is in the worktree's git dir, not the main checkout's.
- `shared()` is `cfg '.sharedDir' "$(root)/.orca"`, resolved from `$PWD`'s repo. A linked worktree's `.orca` is a symlink to the main checkout's (`worktree up`), and `sharedDir` is stored as an absolute path.
- Handoffs are written by `handoff write` only at `$(tdir "$(shared)/handoffs" "$t")/<role>-<stamp>.md`, with front matter carrying `ticket:`, `role:`, `written:`, `by:`, `consumed-by:`.
- `hooks/pretool.sh` decides "is this under the shared handoffs dir" by comparing physical directories (`abspath` on both, then a `"$dir/" == "$base/"*` prefix test).
- Callers of consume: the hook, `handoff write` (replaced live handoffs from `$td`), `handoff read`, `tidy` (files under `$(shared)/handoffs`), `role start --new` (`$drop`, a handoff it listed). `tests/role-sessions.test.sh` calls it from the main checkout on a handoff written there.

## Change

- In `cmd_handoff consume`, after the existence check (the old `*/archive/*` skip is gone; archive/ paths fall to this check and are refused, per Decisions): resolve the file's directory physically (`cd -P "$(dirname "$f")" && pwd -P`; the file exists, so no missing-component walk is needed) and `$(shared)/handoffs` the same way. Refuse with `die`, one message per condition, unless the file's directory's parent equals the resolved handoffs dir (a direct child of `handoffs/<ticket>/`; otherwise "not a handoff: <file> is not directly in <sharedDir>/handoffs/<ticket>/") and `fm role "$f"` is non-empty (otherwise "not a handoff: <file> has no role: in its front matter").
- In `hooks/post-read.sh`, replace the single `cd "${cwd:-.}"` + consume with a loop over `"$cwd" "$(dirname "$f")"`, in that order: try `(cd "$cwd" && orca-lc handoff consume "$f")` when `cwd` is set; if that is refused, try `(cd "$(dirname "$f")" && orca-lc handoff consume "$f")`. The `cwd` goes first so `me id` resolves from the reader's own git dir and `consumed-by:` carries the reader's id, also for a session in a linked worktree whose handoffs live in the main checkout's `.orca` (Excalimbito's review thread on `hooks/post-read.sh` in PR #290). The `cwd` attempt cannot archive a file outside that repo's `sharedDir`, since consume checks the location itself; the file's directory covers a reader whose `cwd` is not the handoff's repo. The comment above the loop states this order. Output and the writer-skip are unchanged. The `*/handoffs/*/archive/*` skip is dropped: consume refuses archive/ paths itself, and the hook prints nothing either way (review round 3 suggestion). The `*/handoffs/*.md` pattern stays as the cheap pre-filter.
- `cmd_handoff` creates `<sharedDir>/handoffs` only in `write` and `list`, never for `consume`: the post-read hook runs consume in non-Orca repos, and it must not create `.orca` there (review round 1, answered "Keeping it"; asserted in `tests/hook-post-read.test.sh`).
- `cmd_tidy` runs each consume in a subshell and keeps going when one refuses (`die` exits), so a file that is not a handoff no longer stops tidy archiving the rest (review round 1 suggestion).

## Tests

`tests/handoff.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

- `handoff consume` on `docs/handoffs/x.md` (with handoff front matter) in an Orca repo: exit 1, file still in place, no `archive/` created.
- `handoff consume` on a file in `.orca/handoffs/<t>/` with no `role:` front matter: exit 1, file in place.
- `handoff consume` on `.orca/handoffs/<t>/sub/x.md` (deeper than one level): exit 1.
- A handoff from `handoff write`: consumed and archived as today.

`tests/hook-post-read.test.sh` (temp dirs only from `temp_dir` in `tests/lib.sh`, never a bare `$(mktemp`, the rule from #350 that `tests/temp-safety.test.sh` case 7 enforces; Excalimbito's review thread on `tests/hook-post-read.test.sh` in PR #290):

- Non-Orca repo, `docs/handoffs/guide.md`, hook run with that repo as `cwd`: nothing printed, file untouched.
- Orca repo, `docs/handoffs/guide.md`, hook run with the repo as `cwd`: nothing printed, file untouched.
- A real handoff read with `cwd` set to a different, non-Orca directory: still consumed (resolved from the file's own directory).
- A reader session in a linked worktree, `sharedDir` at the main checkout's `.orca` (the worktree's `.orca` a symlink to it), hook run with the worktree as `cwd`: the handoff is consumed and `consumed-by:` carries the reader session's id.
- A handoff under a `sharedDir` outside any repo: left in place when `cwd` is a non-Orca directory, consumed when `cwd` is the repo whose config names that `sharedDir` (the `cwd` attempt).
- Existing cases (live handoff consumed, archive skip, writer's own read, subagent read, non-handoff file) keep passing.

## Decisions

- The location and front-matter check lives in `orca-lc handoff consume`, not only in the hook, so every caller is guarded and the hook stays a thin pre-filter — decided by: user (delegated: recommended option).
- The hook runs consume from the session `cwd` first, then from the read file's own directory, so `consumed-by:` keeps the reader's id in a linked worktree and a handoff read from an unrelated `cwd` is still consumed under its own repo's `sharedDir` — decided by: user (2026-12-24), following Excalimbito's review thread on hooks/post-read.sh in PR #290.
- Paths compare physically (`cd -P` / `pwd -P`), as `hooks/pretool.sh`'s leak scan does, so a worktree's `.orca` symlink and a symlinked `sharedDir` both match — decided by: user (delegated: recommended option).
- Only a direct child of `<sharedDir>/handoffs/<ticket>/` counts; anything deeper, including `archive/`, is refused — decided by: user (delegated: recommended option).
- Front matter must carry a non-empty `role:`, as #209 proposes; `ticket:` is not also required — decided by: user (delegated: recommended option).
- A refused consume exits 1 with a message on stderr; the hook keeps discarding stderr and prints nothing — decided by: user (delegated: recommended option).
- Windows backslash paths (#74) stay out of scope — decided by: user (delegated: recommended option).

## Risks

- A handoff written by an older `orca-lc` without `role:` front matter would no longer be consumed on Read. Every `handoff write` since front matter was introduced writes `role:`, so only hand-made files are affected; `handoff read` on them now fails at the consume step after printing, which is visible.
