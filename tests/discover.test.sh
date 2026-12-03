# orca-lc discover create/set/archive/list and orca-lc triage
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
r=$(new_repo); cd "$r" || exit 1
dd="$r/.orca/discoveries"

# discover list with nothing recorded yet: empty, status 0, and no directory made
out=$(orca-lc discover list 2>&1); assert_status $? 0 "discover list on an empty repo"
assert_eq "$out" "" "discover list printed output with no discoveries"
[ ! -e "$dd" ] || fail "discover list created the discoveries directory"

out=$(orca-lc discover some-rule "a rule" 2>&1); assert_status $? 0
assert_eq "$out" "$(native "$dd")/some-rule.md"
f="$dd/some-rule.md"
grep -qx 'rule: a rule' "$f" || fail "no rule line in $f"
grep -qx 'enforced-by: none' "$f" || fail "enforced-by not defaulted to none"
grep -qE '^since: [0-9]{4}-[0-9]{2}-[0-9]{2}$' "$f" || fail "no since date"

orca-lc discover some-rule "again" >/dev/null 2>&1; assert_status $? 1 "same slug twice"
orca-lc discover other "x" bogus >/dev/null 2>&1; assert_status $? 2 "enforced-by outside the list"
[ ! -e "$dd/other.md" ] || fail "refused enforced-by still wrote a file"

echo "just text" > "$dd/loose.md"
orca-lc discover hooked "kept" hook >/dev/null
out=$(orca-lc triage)
assert_contains "$out" "none      some-rule.md  a rule"
assert_contains "$out" "untagged  loose.md"
assert_not_contains "$out" "hooked.md"

orca-lc discover a-fact "a domain fact" reference >/dev/null
out=$(orca-lc discover list); assert_status $? 0 "discover list"
assert_contains "$out" "none      some-rule  a rule"
assert_contains "$out" "hook      hooked  kept"
assert_contains "$out" "reference a-fact  a domain fact"
assert_contains "$out" "untagged  loose"
assert_not_contains "$out" "loose.md" "discover list should print the slug, without .md, for untagged rows too"
assert_eq "$(grep -c . <<<"$out")" "4" "discover list should print one line per live discovery: $out"

out=$(orca-lc discover archive some-rule 2>&1); assert_status $? 1
assert_contains "$out" "still enforced by nothing"
[ -f "$f" ] || fail "refused archive moved the file"

assert_eq "$(orca-lc discover set some-rule hook)" "enforced-by: hook"
out=$(orca-lc discover archive some-rule 2>&1); assert_status $? 0
assert_eq "$out" "$(native "$dd")/archive/some-rule.md"
[ ! -e "$f" ] || fail "archive left the live file"
grep -qE '^archived: [0-9]{4}-[0-9]{2}-[0-9]{2}$' "$dd/archive/some-rule.md" || fail "no archived: line"
assert_not_contains "$(orca-lc triage)" "some-rule.md"
assert_not_contains "$(orca-lc discover list)" "some-rule" "discover list showed an archived discovery"
orca-lc discover list extra >/dev/null 2>&1; assert_status $? 2 "discover list with an argument"

orca-lc discover set missing hook >/dev/null 2>&1; assert_status $? 1 "set of a missing slug"
orca-lc discover set loose bogus >/dev/null 2>&1; assert_status $? 2 "set outside the list"
