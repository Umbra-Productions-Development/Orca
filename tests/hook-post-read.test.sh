# post-read.sh: a Read of a live handoff archives it and tells Claude through additionalContext (#17)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
hook="$ORCA_SRC/hooks/post-read.sh"
r=$(new_repo); cd "$r" || exit 1
HERDR_PANE_ID=pane-w CLAUDE_SESSION_ID=writer orca-lc name --set >/dev/null
write() { HERDR_PANE_ID=pane-w CLAUDE_SESSION_ID=writer orca-lc handoff write "$1" apply; }
# read_as <file> <session_id> [agent_id]: a Read by that session, or by its subagent when agent_id is given
read_as() { F=$1 payload PostToolUse "$r" '{tool_input: {file_path: $ENV.F}}' "{session_id: \"$2\"${3:+, agent_id: \"$3\"}}" | HERDR_PANE_ID=pane-r bash "$hook"; }

f=$(write ABC-1)
[ -f "$f" ] || fail "handoff written at $f"
out=$(read_as "$f" reader); st=$?
assert_status $st 0 "live handoff: exit 0"
[ ! -e "$f" ] || fail "live handoff: moved out of the live folder"
a=$(ls "$r"/.orca/handoffs/abc-1/archive/*.md 2>/dev/null | head -1)
[ -n "$a" ] || fail "live handoff: archived"
jq -e '.hookSpecificOutput.hookEventName == "PostToolUse"' <<<"$out" >/dev/null 2>&1 || fail "live handoff: hookEventName is PostToolUse: $out"
assert_contains "$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)" "orca-lc: handoff consumed and archived at $a" \
  "live handoff: additionalContext names the archive path"

out=$(read_as "$a" reader)
assert_eq "$out" "" "archived handoff: nothing printed"
[ -f "$a" ] || fail "archived handoff: left in place"

f=$(write ABC-2)
out=$(read_as "$f" writer)
assert_eq "$out" "" "writer's own handoff: nothing printed"
[ -f "$f" ] || fail "writer's own handoff: not archived"

f=$(write ABC-3)
read_as "$f" writer sub-1 >/dev/null
[ ! -e "$f" ] || fail "writer's subagent: handoff consumed"

out=$(read_as "$r/README" reader)
assert_eq "$out" "" "non-handoff file: nothing printed"
[ -f "$r/README" ] || fail "non-handoff file: untouched"

# Only handoffs under the file's own repo's sharedDir are consumed (#209)
# read_in <file> <cwd> [session_id]: a Read by another session (reader unless given) with that cwd
read_in() { F=$1 payload PostToolUse "$2" '{tool_input: {file_path: $ENV.F}}' "{session_id: \"${3:-reader}\"}" | HERDR_PANE_ID=pane-r bash "$hook"; }
temp_dir n; git init -q "$n"; mkdir -p "$n/docs/handoffs"; echo guide >"$n/docs/handoffs/guide.md"
out=$(read_in "$n/docs/handoffs/guide.md" "$n")
assert_eq "$out" "" "non-Orca repo docs/handoffs file: nothing printed"
[ -f "$n/docs/handoffs/guide.md" ] && [ ! -e "$n/docs/handoffs/archive" ] || fail "non-Orca repo docs/handoffs file: untouched"
[ ! -e "$n/.orca" ] || fail "non-Orca repo: no .orca created"
mkdir -p "$r/docs/handoffs"; printf -- '---\nticket: abc-9\nrole: apply\nconsumed-by:\n---\n' >"$r/docs/handoffs/guide.md"
out=$(read_in "$r/docs/handoffs/guide.md" "$r")
assert_eq "$out" "" "Orca repo docs/handoffs file: nothing printed"
[ -f "$r/docs/handoffs/guide.md" ] && [ ! -e "$r/docs/handoffs/archive" ] || fail "Orca repo docs/handoffs file: untouched"
mkdir -p "$n/docs/archive/handoffs"; printf -- '---\nticket: abc-9\nrole: apply\nconsumed-by:\n---\n' >"$n/docs/archive/handoffs/guide.md"
out=$(read_in "$n/docs/archive/handoffs/guide.md" "$n")
assert_eq "$out" "" "docs/archive/handoffs file: nothing printed"
[ -f "$n/docs/archive/handoffs/guide.md" ] || fail "docs/archive/handoffs file: untouched"
f=$(write ABC-5)
out=$(read_in "$f" "$n")
[ ! -e "$f" ] || fail "handoff read from another cwd: consumed from its own repo"
assert_contains "$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)" "orca-lc: handoff consumed and archived at" \
  "handoff read from another cwd: additionalContext printed"
# A sharedDir outside any repo: consume from the file's own directory finds no repo and is refused,
# so only a session cwd whose repo names that sharedDir consumes it (#209)
temp_dir sd; so=$(new_repo "{\"project\":\"proj\",\"gate\":\"true\",\"sharedDir\":\"$sd\"}")
f=$(cd "$so" && HERDR_PANE_ID=pane-w orca-lc handoff write ABC-6 apply)
[ "$(dirname "$(dirname "$f")")" = "$sd/handoffs" ] || fail "outside sharedDir: handoff written under it: $f"
out=$(read_in "$f" "$n")
assert_eq "$out" "" "outside sharedDir, cwd not its repo: nothing printed"
[ -f "$f" ] || fail "outside sharedDir, cwd not its repo: left in place"
out=$(read_in "$f" "$so")
[ ! -e "$f" ] || fail "outside sharedDir: consumed through the session cwd"
assert_contains "$(jq -r .hookSpecificOutput.additionalContext <<<"$out" 2>/dev/null)" "orca-lc: handoff consumed and archived at $sd/handoffs/abc-6/archive/" \
  "outside sharedDir: additionalContext names the archive path"
# A reader in a linked worktree whose sharedDir is the main checkout's .orca: consume runs from the
# session cwd first, so consumed-by carries the reader's own id from the worktree's git dir (#209).
# The layout `worktree up` makes: .orca untracked in the main checkout, the worktree's .orca a symlink to it.
m=$(new_repo); wt="$(dirname "$m")/wt"
echo "{\"project\":\"proj\",\"gate\":\"true\",\"sharedDir\":\"$m/.orca\"}" >"$m/.orca/config.json"
git -C "$m" rm -r -q --cached .orca; echo .orca/ >>"$m/.gitignore"
git -C "$m" add .gitignore; git -C "$m" commit -qm "untrack .orca"
git -C "$m" worktree add -q -b wt "$wt"
if ln -s "$m/.orca" "$wt/.orca" 2>/dev/null && [ -L "$wt/.orca" ]; then
  (cd "$wt" && HERDR_PANE_ID=pane-r CLAUDE_SESSION_ID=reader-wt orca-lc name --set >/dev/null)
  f=$(cd "$m" && HERDR_PANE_ID=pane-w orca-lc handoff write ABC-7 apply)
  out=$(read_in "$f" "$wt" reader-wt)
  [ ! -e "$f" ] || fail "worktree reader: handoff consumed"
  a=$(ls "$m"/.orca/handoffs/abc-7/archive/*.md 2>/dev/null | head -1)
  assert_contains "$(sed -n 's/^consumed-by: //p' "$a" 2>/dev/null)" "reader-wt " "worktree reader: consumed-by carries the reader's id"
  # The same handoff named through the worktree's .orca symlink: only physical paths match it to sharedDir
  f=$(cd "$m" && HERDR_PANE_ID=pane-w orca-lc handoff write ABC-8 apply)
  fw="$wt/.orca/handoffs/abc-8/$(basename "$f")"
  out=$(read_in "$fw" "$wt" reader-wt)
  [ ! -e "$f" ] || fail "worktree reader, path through the .orca symlink: handoff consumed"
  a=$(ls "$m"/.orca/handoffs/abc-8/archive/*.md 2>/dev/null | head -1)
  assert_contains "$(sed -n 's/^consumed-by: //p' "$a" 2>/dev/null)" "reader-wt " \
    "worktree reader, path through the .orca symlink: consumed-by carries the reader's id"
else echo "  SKIP: ln -s copies here (no native symlinks); linked-worktree .orca symlink cases skipped"; fi
