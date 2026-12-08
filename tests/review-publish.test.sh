# orca-lc review publish (#23): the findings file posted to the ticket PR as one review. gh is a stub.
export GH_STUB; GH_STUB=$(mktemp -d); export PATH="$ORCA_SRC/tests/stub:$PATH"
echo me > "$GH_STUB/user"

r=$(new_repo '{"project":"p","gate":"true","ticketPattern":"T-[0-9]+"}'); cd "$r" || exit 1
printf '%s\n' 1 2 3 4 5 6 7 8 9 10 > a.sh; git add a.sh; git commit -qm a; git push -q origin main
base_sha=$(git rev-parse HEAD)
git checkout -qb t-1/work; printf '%s\n' 1 2 x y z 6 7 8 9 10 > a.sh; git commit -qam change
sha=$(git rev-parse HEAD)

# pr <head sha> <author>: the one open PR for t-1/work
pr() { jq -n --arg h "$1" --arg a "$2" '[{number: 7, headRefName: "t-1/work", baseRefName: "main", state: "OPEN",
  headRefOid: $h, author: {login: $a}, url: "https://example.test/pull/7"}]' > "$GH_STUB/prs.json"; }
# findings <blocker> <should fix> <suggestion> [dir]: each tier's lines, or none
findings() { { echo "# Review — t-1/work @ $sha vs main"; echo; echo '## Passes'; echo '| Pass | Result |'; echo '|---|---|'
  echo '| orca-spec | ok |'; echo; echo '## Findings'; echo '### Blocker'; echo "$1"; echo '### Should fix'; echo "$2"
  echo '### Suggestion'; echo "$3"; } > "$(git -C "${4:-.}" rev-parse --path-format=absolute --git-dir)/orca-findings.md"; }
reset() { : > "$GH_STUB/calls"; rm -f "$GH_STUB/posted.json" "$GH_STUB/reviews.json" "$GH_STUB/post-fails"; pr "$sha" other; }
no_post() { assert_not_contains "$(cat "$GH_STUB/calls")" "--method POST" "$1: a POST was made"; [ ! -e "$GH_STUB/posted.json" ] || fail "$1: posted"; }
sf='- `a.sh:4` — fix it — line 4 shows it — sources: orca-spec'

# 1. Preview: no --yes posts nothing
reset; findings none "$sf" none
out=$(orca-lc review publish T-1 2>&1); assert_status $? 0 "preview: $out"
assert_contains "$out" "PR #7 https://example.test/pull/7"
assert_contains "$out" "event: COMMENT"
assert_contains "$out" "a.sh:4 [Should fix] fix it"
assert_contains "$out" "preview only"
no_post preview

# 2. Post: one POST, pinned to the sha, the comment tier-opened, the body with the verdict and passes table
reset; findings none "$sf" none
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "post: $out"
assert_contains "$out" "https://example.test/review/1"
assert_eq "$(grep -c -- '--method POST' "$GH_STUB/calls")" 1 "post: not exactly one POST"
p="$GH_STUB/posted.json"
assert_eq "$(jq -r .commit_id "$p")" "$sha"
assert_eq "$(jq -r .event "$p")" COMMENT
assert_eq "$(jq -c '[.comments[] | {path, line, side}]' "$p")" '[{"path":"a.sh","line":4,"side":"RIGHT"}]'
assert_eq "$(jq -r '.comments[0].body | startswith("**Should fix** — fix it")' "$p")" true "post: comment body: $(jq -r '.comments[0].body' "$p")"
assert_eq "$(jq -r '.body | startswith("Reviewed at `'"$sha"'` against `main`: COMMENT")' "$p")" true "post: body: $(jq -r .body "$p")"
assert_contains "$(jq -r .body "$p")" "| orca-spec | ok |"
assert_not_contains "$(jq -r .body "$p")" "Findings outside the diff"

# 3. APPROVE: only suggestions
reset; findings none none '- `a.sh:3` — maybe — e — sources: orca-spec'
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "approve: $out"
assert_eq "$(jq -r .event "$GH_STUB/posted.json")" APPROVE
# every tier none: APPROVE with no comments (an empty findings array, which bash 3.2 under set -u must not trip on)
reset; findings none none none
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "all none: $out"
assert_eq "$(jq -c '[.event, (.comments | length)]' "$GH_STUB/posted.json")" '["APPROVE",0]' "all none: $(cat "$GH_STUB/posted.json")"
# the claim ends at the first " — ": evidence holding one stays whole
reset; findings none '- `a.sh:4` — claim — ev has — dash — sources: s' none
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "dash in evidence: $out"
assert_eq "$(jq -r '.comments[0].body' "$GH_STUB/posted.json")" "$(printf '%s\n\n%s\n\n%s' '**Should fix** — claim' 'ev has — dash' 'Sources: s')"

# 4. Placement: a range in one hunk is multi-line; a range ending in a hunk anchors at its end; the rest go to the body
reset
findings '- `—` — no tests — none under tests — sources: orca-spec' \
  "$(printf '%s\n' '- `a.sh:4-5` — range — e1 — sources: s1' '- `a.sh:2-4` — straddles — e2 — sources: s2')" \
  "$(printf '%s\n' '- `a.sh:9` — outside — e3 — sources: s3' '- `README:1` — not in diff — e4 — sources: s4')"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "placement: $out"
p="$GH_STUB/posted.json"
assert_eq "$(jq -c '[.comments[] | {line, start_line}]' "$p")" '[{"line":5,"start_line":4},{"line":4,"start_line":null}]'
assert_eq "$(jq -r '.comments[0].start_side' "$p")" RIGHT
b=$(jq -r .body "$p")
assert_contains "$b" '### Findings outside the diff'
assert_eq "$(sed -n '/^### Findings outside the diff$/,$p' <<<"$b" | sed 1d)" "$(printf '%s\n' \
  '- **Blocker** — `—` — no tests — none under tests — sources: orca-spec' \
  '- **Suggestion** — `a.sh:9` — outside — e3 — sources: s3' \
  '- **Suggestion** — `README:1` — not in diff — e4 — sources: s4')" "placement: body findings: $b"
# a stale local main (behind origin/main) does not widen the diff: the base resolves to origin/main first
git branch -f main "$base_sha~1"
reset; findings none none '- `a.sh:9` — outside — e3 — sources: s3'
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "stale local main: $out"
assert_eq "$(jq '.comments | length' "$GH_STUB/posted.json")" 0 "stale local main: placed inline: $(cat "$GH_STUB/posted.json")"
git branch -f main "$base_sha"

# 5. Stale: the PR head moved past the reviewed sha
reset; findings none "$sf" none; pr "$base_sha" other
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 1 "stale: $out"
assert_contains "$out" "re-review first"; no_post stale

# 6. Own PR: refused with and without --yes, naming the findings file
ff="$(git rev-parse --path-format=absolute --git-dir)/orca-findings.md"
for y in "" --yes; do
  reset; findings none "$sf" none; pr "$sha" me
  out=$(orca-lc review publish T-1 $y 2>&1); assert_status $? 1 "own PR $y: $out"
  assert_contains "$out" "$ff"; no_post "own PR $y"
done

# 7. Once: a review by the gh user at the sha is already there
reset; findings none "$sf" none
jq -n --arg s "$sha" '[{user: {login: "me"}, commit_id: $s, html_url: "https://example.test/review/0"}]' > "$GH_STUB/reviews.json"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 1 "once: $out"
assert_contains "$out" "already published"; assert_contains "$out" "https://example.test/review/0"; no_post once
# a review by someone else, or at another sha, does not count
jq -n --arg s "$sha" --arg o "$base_sha" '[{user: {login: "x"}, commit_id: $s}, {user: {login: "me"}, commit_id: $o}]' > "$GH_STUB/reviews.json"
out=$(orca-lc review publish T-1 2>&1); assert_status $? 0 "once, other reviews: $out"

# 8. No PR, no findings file, no worktree
reset; findings none "$sf" none; echo '[]' > "$GH_STUB/prs.json"
out=$(orca-lc review publish T-1 2>&1); assert_status $? 1 "no PR: $out"; assert_contains "$out" "no open PR for t-1/work"
reset; rm "$ff"
out=$(orca-lc review publish T-1 2>&1); assert_status $? 1 "no findings: $out"; assert_contains "$out" "no findings file: $ff"
out=$(orca-lc review publish T-9 2>&1); assert_status $? 1 "no worktree: $out"; assert_contains "$out" "no worktree for T-9"
# a findings file that does not parse
echo 'not a review' > "$ff"
out=$(orca-lc review publish T-1 2>&1); assert_status $? 1 "bad findings: $out"; assert_contains "$out" "$ff"; no_post "bad findings"

# 9. Worktree lookup: run from the main checkout, the findings file read from the linked worktree's gitdir
rm -f "$ff"; git checkout -q main; wt="$(dirname "$r")/wt-t1"; git worktree add -q "$wt" t-1/work
reset; findings none "$sf" none "$wt"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "linked worktree: $out"
assert_eq "$(jq -r .commit_id "$GH_STUB/posted.json")" "$sha"

# 10. POST fails: gh's message is printed, exit 1
reset; touch "$GH_STUB/post-fails"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 1 "post fails: $out"
assert_contains "$out" "HTTP 422"

# 11. Usage
out=$(orca-lc review 2>&1); assert_status $? 2 "review alone: $out"
out=$(orca-lc review foo 2>&1); assert_status $? 2 "review foo: $out"
reset; out=$(orca-lc review-queue 2>&1)
assert_contains "$(cat "$GH_STUB/calls")" "pr list --state open --json number,title,author,isDraft,reviews,updatedAt" "review-queue did not run cmd_review_queue"

# 12. Several worktrees carry the ticket: refused, naming each, nothing posted
wt2="$(dirname "$r")/wt-t1-other"; git worktree add -q -b t-1/other "$wt2" t-1/work
reset; out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 1 "several worktrees: $out"
assert_contains "$out" "several worktrees for T-1"; assert_contains "$out" "$(native "$wt")"; assert_contains "$out" "$(native "$wt2")"; no_post "several worktrees"

# 13. A large diff: the hunk list passes Linux's 128 KiB cap on one argument, yet placement and the post work
git worktree remove -f "$wt2"; big="$wt/a-file-with-a-long-name-so-each-hunk-weighs-more-in-the-hunk-list-that-placement-reads.txt"
seq 1 6000 > "$big"; git -C "$wt" add .; git -C "$wt" commit -qm big; git -C "$wt" push -q origin t-1/work:main 2>/dev/null
seq 1 6000 | awk 'NR % 2 { print "x" NR; next } { print }' > "$big"; git -C "$wt" commit -qam bigger; sha=$(git -C "$wt" rev-parse HEAD)
[ "$(git -C "$wt" diff -U0 HEAD~1 HEAD | grep -c '^@@')" -ge 3000 ] || fail "large diff: too few hunks"
reset; findings none "- \`$(basename "$big"):5999\` — last hunk — e — sources: s" none "$wt"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "large diff: $out"
assert_eq "$(jq -c '[.comments[] | {line}]' "$GH_STUB/posted.json")" '[{"line":5999}]' "large diff: $(head -c 500 "$GH_STUB/posted.json")"
# its temp files go on success and on failure
left=$(ls -A "$TMPDIR"); touch "$GH_STUB/post-fails"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 1 "large diff, post fails: $out"
assert_eq "$(ls -A "$TMPDIR")" "$left" "large diff: temp files left behind"

# 14. Paths git prints apart: one holding a space (+++ ends in a TAB) and a UTF-8 one (C-quoted unless quotePath is off)
printf '1\n' > "$wt/f b.txt"; printf '1\n' > "$wt/ç.txt"; git -C "$wt" add .; git -C "$wt" commit -qm paths; sha=$(git -C "$wt" rev-parse HEAD)
reset; findings none "$(printf '%s\n' '- `f b.txt:1` — space — e — sources: s' '- `ç.txt:1` — utf8 — e — sources: s')" none "$wt"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "paths: $out"
assert_eq "$(jq -c '[.comments[] | {path, line}]' "$GH_STUB/posted.json")" '[{"path":"f b.txt","line":1},{"path":"ç.txt","line":1}]' "paths: $(cat "$GH_STUB/posted.json")"

# 15. A reversed range (path:5-3) is placed as 3-5, never with start_line past line
printf '%s\n' 1 2 3 4 5 > "$wt/r.txt"; git -C "$wt" add .; git -C "$wt" commit -qm range; sha=$(git -C "$wt" rev-parse HEAD)
reset; findings none '- `r.txt:5-3` — reversed — e — sources: s' none "$wt"
out=$(orca-lc review publish T-1 --yes 2>&1); assert_status $? 0 "reversed range: $out"
assert_eq "$(jq -c '[.comments[] | {line, start_line}]' "$GH_STUB/posted.json")" '[{"line":5,"start_line":3}]' "reversed range: $(cat "$GH_STUB/posted.json")"
