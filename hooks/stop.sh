#!/usr/bin/env bash
# Stop: one line of what is left undone, as {systemMessage} on stdout: shown to the user, never to Claude.
# Checks: a stale gate, uncommitted changes, the test lock in this worktree, and a test lock this session
# left on in another worktree of the repo. Never blocks and never continues the turn.
set -uo pipefail
in=$(cat)
cwd=$(jq -r '.cwd // empty' <<<"$in"); cd "${cwd:-.}" 2>/dev/null || exit 0
root=$(git rev-parse --show-toplevel 2>/dev/null) || exit 0
[ -f "$root/.orca/config.json" ] || exit 0
[ "$(jq -r '.stop_hook_active // false' <<<"$in")" = true ] && exit 0
left=()
orca-lc gate-fresh || left+=("gate stale")
[ -n "$(git status --porcelain 2>/dev/null)" ] && left+=("uncommitted changes")
[ "$(orca-lc test-lock status 2>/dev/null)" = unlocked ] && left+=("test-lock still on")
# A lock this session left on in another worktree of the repo: its marker's first line is this session's id.
sid=$(jq -r '.session_id // empty' <<<"$in")
if [ -n "$sid" ] && own=$(git rev-parse --absolute-git-dir 2>/dev/null); then
  while IFS= read -r line; do
    case "$line" in "worktree "*) ;; *) continue;; esac
    p=${line#worktree }; [ -d "$p" ] || continue
    gd=$(git -C "$p" rev-parse --absolute-git-dir 2>/dev/null) || continue
    [ "$gd" = "$own" ] && continue
    m="$gd/orca-allow-test-edits"; [ -f "$m" ] || continue
    first=; IFS= read -r first <"$m" || true
    [ "$first" = "$sid" ] && left+=("test-lock still on in $(basename "$p")")
  done < <(git worktree list --porcelain 2>/dev/null)
fi
[ ${#left[@]} -gt 0 ] && jq -n --arg m "orca-lc: before calling this done: ${left[*]}." '{systemMessage: $m}'
exit 0
