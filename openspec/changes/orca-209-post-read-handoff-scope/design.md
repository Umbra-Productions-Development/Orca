# Design: consume only real handoffs

## Context

Established facts:

- `hooks/post-read.sh` matches `*/handoffs/*/archive/*` (skip) then `*/handoffs/*.md`, skips the writer's own read, `cd`s into the hook's `cwd` and runs `orca-lc handoff consume "$f"`, printing `additionalContext` only when consume succeeds.
- `cmd_handoff consume` (`bin/orca-lc`) skips `*/archive/*`, requires the file to exist, reads `role:` and `written:` with `fm`, stamps `consumed-by:` and moves the file to `$(dirname "$f")/archive`. It checks neither location nor front matter.
- `shared()` is `cfg '.sharedDir' "$(root)/.orca"`, resolved from `$PWD`'s repo. A linked worktree's `.orca` is a symlink to the main checkout's (`worktree up`), and `sharedDir` is stored as an absolute path.
- Handoffs are written by `handoff write` only at `$(tdir "$(shared)/handoffs" "$t")/<role>-<stamp>.md`, with front matter carrying `ticket:`, `role:`, `written:`, `by:`, `consumed-by:`.
- `hooks/pretool.sh` decides "is this under the shared handoffs dir" by comparing physical directories (`abspath` on both, then a `"$dir/" == "$base/"*` prefix test).
- Callers of consume: the hook, `handoff write` (replaced live handoffs from `$td`), `handoff read`, `tidy` (files under `$(shared)/handoffs`), `role start --new` (`$drop`, a handoff it listed). `tests/role-sessions.test.sh` calls it from the main checkout on a handoff written there.

## Change

- In `cmd_handoff consume`, after the existence check (the old `*/archive/*` skip is gone; archive/ paths fall to this check and are refused, per Decisions): resolve the file's directory physically (`cd -P "$(dirname "$f")" && pwd -P`; the file exists, so no missing-component walk is needed) and `$(shared)/handoffs` the same way. Refuse with `die`, one message per condition, unless the file's directory's parent equals the resolved handoffs dir (a direct child of `handoffs/<ticket>/`; otherwise "not a handoff: <file> is not directly in <sharedDir>/handoffs/<ticket>/") and `fm role "$f"` is non-empty (otherwise "not a handoff: <file> has no role: in its front matter").
- In `hooks/post-read.sh`, replace the single `cd "${cwd:-.}"` + consume with: try `(cd "$(dirname "$f")" && orca-lc handoff consume "$f")`; if that fails and `cwd` is set, try `(cd "$cwd" && orca-lc handoff consume "$f")`. Output and the writer-skip are unchanged. The `*/handoffs/*/archive/*` skip is dropped: consume refuses archive/ paths itself, and the hook prints nothing either way (review round 3 suggestion). The `*/handoffs/*.md` pattern stays as the cheap pre-filter.
- `cmd_handoff` creates `<sharedDir>/handoffs` only in `write` and `list`, never for `consume`: the post-read hook runs consume in non-Orca repos, and it must not create `.orca` there (review round 1, answered "Keeping it"; asserted in `tests/hook-post-read.test.sh`).
- `cmd_tidy` runs each consume in a subshell and keeps going when one refuses (`die` exits), so a file that is not a handoff no longer stops tidy archiving the rest (review round 1 suggestion).

## Tests

`tests/handoff.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

- `handoff consume` on `docs/handoffs/x.md` (with handoff front matter) in an Orca repo: exit 1, file still in place, no `archive/` created.
- `handoff consume` on a file in `.orca/handoffs/<t>/` with no `role:` front matter: exit 1, file in place.
- `handoff consume` on `.orca/handoffs/<t>/sub/x.md` (deeper than one level): exit 1.
- A handoff from `handoff write`: consumed and archived as today.

`tests/hook-post-read.test.sh`:

- Non-Orca repo, `docs/handoffs/guide.md`, hook run with that repo as `cwd`: nothing printed, file untouched.
- Orca repo, `docs/handoffs/guide.md`, hook run with the repo as `cwd`: nothing printed, file untouched.
- A real handoff read with `cwd` set to a different, non-Orca directory: still consumed (resolved from the file's own directory).
- A handoff under a `sharedDir` outside any repo: left in place when `cwd` is a non-Orca directory, consumed when `cwd` is the repo whose config names that `sharedDir` (the fallback).
- Existing cases (live handoff consumed, archive skip, writer's own read, subagent read, non-handoff file) keep passing.

## Decisions

- The location and front-matter check lives in `orca-lc handoff consume`, not only in the hook, so every caller is guarded and the hook stays a thin pre-filter — decided by: user (delegated: recommended option).
- The `sharedDir` that decides is the one of the read file's own repo (consume run from the file's directory), falling back to the session `cwd`'s repo for a `sharedDir` outside any repo — decided by: user (delegated: recommended option); follows the triage suggestion on #209.
- Paths compare physically (`cd -P` / `pwd -P`), as `hooks/pretool.sh`'s leak scan does, so a worktree's `.orca` symlink and a symlinked `sharedDir` both match — decided by: user (delegated: recommended option).
- Only a direct child of `<sharedDir>/handoffs/<ticket>/` counts; anything deeper, including `archive/`, is refused — decided by: user (delegated: recommended option).
- Front matter must carry a non-empty `role:`, as #209 proposes; `ticket:` is not also required — decided by: user (delegated: recommended option).
- A refused consume exits 1 with a message on stderr; the hook keeps discarding stderr and prints nothing — decided by: user (delegated: recommended option).
- Windows backslash paths (#74) stay out of scope — decided by: user (delegated: recommended option).

## Risks

- A handoff written by an older `orca-lc` without `role:` front matter would no longer be consumed on Read. Every `handoff write` since front matter was introduced writes `role:`, so only hand-made files are affected; `handoff read` on them now fails at the consume step after printing, which is visible.
