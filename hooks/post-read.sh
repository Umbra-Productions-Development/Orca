#!/usr/bin/env bash
# PostToolUse Read: a handoff read once is being worked on, so it is consumed and archived. The archive path
# reaches Claude as hookSpecificOutput.additionalContext (one JSON object on stdout); plain stdout would not.
set -uo pipefail
in=$(cat)
f=$(jq -r '.tool_input.file_path // ""' <<<"$in")
case "$f" in
  */handoffs/*/archive/*) exit 0;;
  */handoffs/*.md)
    # The writer reading back its own fresh handoff is not working it. A subagent shares its parent's
    # session_id and carries agent_id; it reads the handoff to work it.
    sid=$(jq -r '.session_id // empty' <<<"$in"); aid=$(jq -r '.agent_id // empty' <<<"$in")
    [ -n "$sid" ] && [ -z "$aid" ] && [ "$(sed -n 's/^by: //p' "$f" 2>/dev/null | head -1)" = "$sid" ] && exit 0
    # The file's own repo decides its sharedDir; the session cwd covers a sharedDir outside any repo (#209).
    # consume refuses anything that is not a handoff under that sharedDir, so ordinary files stay put.
    cwd=$(jq -r '.cwd // empty' <<<"$in")
    export CLAUDE_SESSION_ID="$sid"  # orca-lc reads identity by the payload's session id
    { a=$(cd "$(dirname "$f")" 2>/dev/null && orca-lc handoff consume "$f" 2>/dev/null) \
      || { [ -n "$cwd" ] && a=$(cd "$cwd" 2>/dev/null && orca-lc handoff consume "$f" 2>/dev/null); }; } && jq -n --arg m "orca-lc: handoff consumed and archived at $a" \
      '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}';;
esac
exit 0
