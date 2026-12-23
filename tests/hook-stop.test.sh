# stop.sh: undone work as one {systemMessage} JSON object, never blocking (#17)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
hook="$ORCA_SRC/hooks/stop.sh"
r=$(new_repo)
run() { out=$(payload Stop "$r" "$@" | bash "$hook"); st=$?; }
msg() { jq -er .systemMessage <<<"$out" 2>/dev/null; }

run; assert_status $st 0 "stale gate: exit 0"
jq -e 'type == "object" and (keys == ["systemMessage"])' <<<"$out" >/dev/null 2>&1 || fail "stale gate: stdout is one {systemMessage} object: $out"
assert_contains "$(msg)" "orca-lc: before calling this done: gate stale." "stale gate: named"

(cd "$r" && orca-lc gate >/dev/null 2>&1) || fail "gate passes in the test repo"
run; assert_status $st 0 "clean and fresh: exit 0"
assert_eq "$out" "" "clean tree with a fresh gate: nothing printed"

echo x > "$r/new-file"
run; assert_status $st 0 "uncommitted: exit 0"
assert_contains "$(msg)" "uncommitted changes" "uncommitted changes: named"
rm "$r/new-file"

# A lock this session left on in another worktree is named by its basename; another session's is not (#142)
w="$(dirname "$r")/W"; git -C "$r" worktree add -q -b w "$w" || fail "worktree add"
(cd "$r" && orca-lc gate >/dev/null 2>&1) || fail "gate passes after worktree add"
(cd "$w" && CLAUDE_CODE_SESSION_ID=test-session orca-lc test-lock on >/dev/null)
run; assert_status $st 0 "lock in another worktree: exit 0"
assert_contains "$(msg)" "test-lock still on in W" "this session's lock in another worktree: named"
(cd "$w" && CLAUDE_CODE_SESSION_ID=other orca-lc test-lock on >/dev/null)
run; assert_eq "$out" "" "another session's lock in another worktree: nothing printed"
(cd "$w" && unset CLAUDE_CODE_SESSION_ID && orca-lc test-lock on >/dev/null)
run; assert_eq "$out" "" "empty marker in another worktree: nothing printed"
(cd "$w" && CLAUDE_CODE_SESSION_ID=test-session orca-lc test-lock on >/dev/null && orca-lc test-lock off >/dev/null)
run; assert_eq "$out" "" "after test-lock off in the other worktree: nothing printed"

(cd "$r" && orca-lc gate >/dev/null 2>&1 && CLAUDE_CODE_SESSION_ID=other orca-lc test-lock on >/dev/null)
run; assert_status $st 0 "test lock: exit 0"
assert_contains "$(msg)" "test-lock still on" "own worktree locked by another session: still named"

run '{stop_hook_active: true}'; assert_status $st 0 "stop_hook_active: exit 0"
assert_eq "$out" "" "stop_hook_active: nothing printed"

temp_dir plain; git init -q "$plain"
out=$(payload Stop "$plain" | bash "$hook"); st=$?
assert_status $st 0 "outside an Orca repo: exit 0"
assert_eq "$out" "" "outside an Orca repo: nothing printed"
