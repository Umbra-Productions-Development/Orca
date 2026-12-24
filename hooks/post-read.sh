#!/usr/bin/env bash
# PostToolUse Read: a handoff read once is being worked on, so it is consumed and archived. The archive path
# reaches Claude as hookSpecificOutput.additionalContext (one JSON object on stdout); plain stdout would not.
set -uo pipefail
in=$(cat)
f=$(jq -r '.tool_input.file_path // ""' <<<"$in")
case "$f" in
  */handoffs/*.md)
    # The writer reading back its own fresh handoff is not working it. A subagent shares its parent's
    # session_id and carries agent_id; it reads the handoff to work it.
    sid=$(jq -r '.session_id // empty' <<<"$in"); aid=$(jq -r '.agent_id // empty' <<<"$in")
    [ -n "$sid" ] && [ -z "$aid" ] && [ "$(sed -n 's/^by: //p' "$f" 2>/dev/null | head -1)" = "$sid" ] && exit 0
    # consume runs from the session cwd first, so consumed-by carries the reader's id from its own git dir (a linked
    # worktree included), then from the file's own directory for a handoff of another repo (#209). consume refuses
    # anything that is not a handoff under that directory's sharedDir, archive/ included, so those files stay put.
    cwd=$(jq -r '.cwd // empty' <<<"$in")
    export CLAUDE_SESSION_ID="$sid"  # orca-lc reads identity by the payload's session id
    for d in "$cwd" "$(dirname "$f")"; do
      [ -n "$d" ] && a=$(cd "$d" 2>/dev/null && orca-lc handoff consume "$f" 2>/dev/null) || continue
      jq -n --arg m "orca-lc: handoff consumed and archived at $a" \
        '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
      break
    done;;
esac
exit 0
