# orca-lc discover create/set/archive/list and orca-lc triage
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
r=$(new_repo); cd "$r" || exit 1
dd="$r/.orca/discoveries"

# discover list with nothing recorded yet: empty, status 0, and no directory made
out=$(orca-lc discover list 2>&1); assert_status $? 0 "discover list on an empty repo"
assert_eq "$out" "" "discover list printed output with no discoveries"
[ ! -e "$dd" ] || fail "discover list created the discoveries directory"
assert_not_contains "$(orca-lc context 2>/dev/null)" "awaiting enforcement" "context counted discoveries with none recorded"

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

# triage keeps main's selection: any `enforced-by: none…` line, the one `discover archive` refuses
printf -- '---\nrule: later\nenforced-by: none # for now\n---\n' > "$dd/prefixed.md"
# frontmatter with no enforced-by line: untagged in both list and triage, never a blank first column
printf -- '---\nrule: no tag\n---\n' > "$dd/no-by.md"
out=$(orca-lc triage)
assert_contains "$out" "none      prefixed.md  later"
assert_contains "$out" "untagged  no-by.md  no tag"
orca-lc discover archive prefixed >/dev/null 2>&1; assert_status $? 1 "archive of an enforced-by none… file"
out=$(orca-lc discover list)
assert_contains "$out" "untagged  no-by  no tag"
assert_not_contains "$out" "$(printf '%-9s no-by' '')" "discover list printed a blank first column"

# context counts triage's rows: loose, prefixed, no-by
assert_contains "$(orca-lc context 2>/dev/null)" "discoveries awaiting enforcement: 3 (orca-lc triage)"

# frontmatter only: a body line that looks like enforced-by does not tag a file whose frontmatter has none
printf -- '---\nrule: body tag\n---\n\nenforced-by: hook\n' > "$dd/body-by.md"
# enforced-by:none with no space after the colon is none
printf -- '---\nrule: tight\nenforced-by:none\n---\n' > "$dd/tight.md"
out=$(orca-lc discover list)
assert_contains "$out" "untagged  body-by  body tag"
assert_contains "$out" "none      tight  tight"
out=$(orca-lc triage)
assert_contains "$out" "untagged  body-by.md  body tag"
assert_contains "$out" "none      tight.md  tight"
orca-lc discover archive tight >/dev/null 2>&1; assert_status $? 1 "archive of an enforced-by:none file"
assert_contains "$(orca-lc context 2>/dev/null)" "discoveries awaiting enforcement: 5 (orca-lc triage)"
# a body `enforced-by: none` under a frontmatter that names an enforcer: triage skips it and the count stays
# (main read the whole file, so it listed and counted this one)
printf -- '---\nrule: hooked\nenforced-by: hook\n---\n\nenforced-by: none\n' > "$dd/body-none.md"
assert_not_contains "$(orca-lc triage)" "body-none.md" "triage read a body enforced-by: none"
assert_contains "$(orca-lc discover list)" "hook      body-none  hooked"
assert_contains "$(orca-lc context 2>/dev/null)" "discoveries awaiting enforcement: 5 (orca-lc triage)"

# discover set edits the frontmatter only: a body line is left alone, a missing line is added, and a file
# with no frontmatter is refused
assert_eq "$(orca-lc discover set body-by memory)" "enforced-by: memory"
assert_eq "$(tail -1 "$dd/body-by.md")" "enforced-by: hook" "discover set rewrote a body line"
assert_contains "$(orca-lc discover list)" "memory    body-by  body tag"
assert_eq "$(orca-lc discover set no-by skill)" "enforced-by: skill"
assert_eq "$(grep -c '^enforced-by:' "$dd/no-by.md")" "1" "discover set should add one enforced-by line"
assert_contains "$(orca-lc discover list)" "skill     no-by  no tag"
out=$(orca-lc discover set loose hook 2>&1); assert_status $? 1 "set of a file with no frontmatter"
assert_contains "$out" "has no frontmatter"
assert_eq "$(cat "$dd/loose.md")" "just text" "refused set changed the file"
# a failed write leaves the file whole and fails: the new text goes to a temp file beside it, then a rename,
# here a mv that fails
temp_dir nm; printf '#!/bin/sh\nexit 1\n' >"$nm/mv"; chmod +x "$nm/mv"
before=$(cat "$dd/no-by.md")
out=$(PATH="$nm:$PATH" orca-lc discover set no-by hook 2>&1); assert_status $? 1 "set whose rename fails"
assert_contains "$out" "could not rewrite"
assert_eq "$(cat "$dd/no-by.md")" "$before" "a failed set changed the file"
assert_eq "$(ls "$dd" | grep -c '\.tmp\.')" "0" "a failed set left its temp file"
rm -rf "$nm"

# an opening --- with no closing one is not frontmatter: a body `enforced-by:` line does not tag it, it lists
# as untagged with no rule column, and discover set refuses it as it refuses any file without frontmatter
printf -- '---\nrule: never closed\n\nenforced-by: hook\n' > "$dd/unclosed.md"
out=$(orca-lc discover list)
assert_contains "$out" "untagged  unclosed"
assert_not_contains "$out" "unclosed  " "an unclosed frontmatter got a rule column"
assert_contains "$(orca-lc triage)" "untagged  unclosed.md"
out=$(orca-lc discover set unclosed skill 2>&1); assert_status $? 1 "set of a file with an unclosed frontmatter"
assert_contains "$out" "has no frontmatter"

# a hand-written `enforced-by: untagged` is a value like any other `set` does not accept: discover list shows it
# as written, and triage skips it as it skips every value other than a missing one or `none…`
printf -- '---\nrule: hand tag\nenforced-by: untagged\n---\n' > "$dd/lit-untagged.md"
assert_contains "$(orca-lc discover list)" "untagged  lit-untagged  hand tag"
assert_not_contains "$(orca-lc triage)" "lit-untagged.md"

# a large file keeps its frontmatter: the check reads in one process, so no SIGPIPE under pipefail reads it as
# untagged. About 1 MB of body, a size the piped check misread on every run, so one run is enough.
{ printf -- '---\nrule: big rule\nenforced-by: none\n---\n'; yes 'a body line of the large discovery' | head -c 1000000; } > "$dd/big.md"
assert_contains "$(orca-lc discover list)" "none      big  big rule"
out=$(orca-lc discover archive big 2>&1); assert_status $? 1 "archive of a large none file"
assert_contains "$out" "still enforced by nothing"
[ -f "$dd/big.md" ] || fail "refused archive moved the large file"

# `---` on lines 1 and 2 is an empty frontmatter: the body's enforced-by: and rule: lines are not read, and
# set inserts its line between the two `---`, where the readers then find it
printf -- '---\n---\n\nenforced-by: hook\nrule: body rule\n' > "$dd/emptyfm.md"
out=$(orca-lc discover list)
assert_contains "$out" "untagged  emptyfm"
assert_not_contains "$out" "body rule" "an empty frontmatter read its rule from the body"
assert_contains "$(orca-lc triage)" "untagged  emptyfm.md"
out=$(orca-lc discover set emptyfm skill 2>&1); assert_status $? 0 "set into an empty frontmatter"
assert_eq "$out" "enforced-by: skill"
assert_eq "$(sed -n 2p "$dd/emptyfm.md")" "enforced-by: skill" "set did not insert into the empty frontmatter"
grep -qx 'enforced-by: hook' "$dd/emptyfm.md" || fail "set changed the body line"
assert_contains "$(orca-lc discover list)" "skill     emptyfm  "

# discover archive reads the same frontmatter: a file with no enforced-by: value there is archived, as design.md
# Decisions accepts for untagged files, even when its body has an `enforced-by: none` line main's grep refused
printf -- 'body only\n\nenforced-by: none\n' > "$dd/body-only-none.md"
assert_contains "$(orca-lc triage)" "untagged  body-only-none.md"
out=$(orca-lc discover archive body-only-none 2>&1); assert_status $? 0 "archive of an untagged file with a body enforced-by: none"
[ -f "$dd/archive/body-only-none.md" ] || fail "archive did not move the untagged file"
