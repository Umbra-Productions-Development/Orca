# orca-lc test-lock on|off|status, and pretool.sh blocking Edit/Write/MultiEdit of testGlob files while locked
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
edit() { jq -n --arg t "$1" --arg c "$2" --arg f "$3" '{tool_name:$t, cwd:$c, tool_input:{file_path:$f}}' | bash "$ORCA_SRC/hooks/pretool.sh" 2>"$TMPDIR/err"; echo $?; }

r=$(new_repo '{"project":"p","gate":"true","testGlob":"[/\\\\]tests[/\\\\]"}'); cd "$r" || exit 1
assert_eq "$(orca-lc test-lock status)" locked "fresh repo"
assert_eq "$(orca-lc test-lock)" locked "status is the default"
orca-lc test-lock on >/dev/null; assert_eq "$(orca-lc test-lock status)" unlocked "after on"
orca-lc test-lock off >/dev/null; assert_eq "$(orca-lc test-lock status)" locked "after off"
orca-lc test-lock bogus >/dev/null 2>&1; assert_status $? 2 "unknown subcommand"

# on writes the session id into the marker (#142); with the variable unset the marker is empty
m="$(git rev-parse --absolute-git-dir)/orca-allow-test-edits"
CLAUDE_CODE_SESSION_ID=s1 orca-lc test-lock on >/dev/null
assert_eq "$(head -n1 "$m")" s1 "on: the marker's first line is the session id"
assert_eq "$(orca-lc test-lock status)" unlocked "on with a session id: unlocked"
orca-lc test-lock off >/dev/null
(unset CLAUDE_CODE_SESSION_ID; orca-lc test-lock on >/dev/null)
[ -f "$m" ] && [ ! -s "$m" ] || fail "on without a session id: the marker is empty"
assert_eq "$(orca-lc test-lock status)" unlocked "on without a session id: unlocked"
orca-lc test-lock off >/dev/null

t="$r/tests/x.test.sh"
for tool in Edit Write MultiEdit; do
  assert_eq "$(edit $tool "$r" "$t")" 2 "$tool of a test file while locked"
  assert_contains "$(cat "$TMPDIR/err")" "test file edit blocked"
  orca-lc test-lock on >/dev/null
  assert_eq "$(edit $tool "$r" "$t")" 0 "$tool of a test file after test-lock on"
  orca-lc test-lock off >/dev/null
  assert_eq "$(edit $tool "$r" "$t")" 2 "$tool of a test file after test-lock off"
done
assert_eq "$(edit Edit "$r" "$r/src/a.sh")" 0 "non-test path while locked"

r=$(new_repo)
assert_eq "$(edit Edit "$r" "$r/tests/x.test.sh")" 0 "no testGlob: test path blocked"
