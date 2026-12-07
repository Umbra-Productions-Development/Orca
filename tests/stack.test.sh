# orca-lc stack: a 3-change stack opened as 3 PRs with the right bases, then rebased after the
# bottom PR is squash-merged, with plain git + gh pr and with gh stack (#7). gh is a stub.
export GH_STUB; GH_STUB=$(mktemp -d); export PATH="$ORCA_SRC/tests/stub:$PATH"
commit() { echo "$1" > "$1"; git add "$1"; git commit -qm "$1"; }
base_of() { jq -r --arg h "$1" '.[] | select(.headRefName==$h) | .baseRefName' "$GH_STUB/prs.json"; }
# What GitHub does on a squash merge: one new commit on main, PR marked merged.
squash_merge() { local c; c=$(mktemp -d); git clone -q "$(git remote get-url origin)" "$c"
  git -C "$c" merge -q --squash "origin/$1" >/dev/null && git -C "$c" commit -qm "$1 (squash)" && git -C "$c" push -q origin main
  jq --arg h "$1" 'map(if .headRefName==$h then .state="MERGED" else . end)' "$GH_STUB/prs.json" > "$GH_STUB/t" && mv "$GH_STUB/t" "$GH_STUB/prs.json"; }

# ---- plain git + gh pr
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git"}'); cd "$r" || exit 1
out=$(orca-lc stack add two 2>&1); assert_status $? 1 "stack add on main: $out"; assert_contains "$out" "ticket branch"
git checkout -q -b abc-1/one; commit one
# A review fixup: the squash no longer matches any single commit, so git can't skip them by patch.
echo fixup >> one; git commit -qam "one fixup"
assert_contains "$(orca-lc stack add two)" "abc-1/two on abc-1/one"; commit two
orca-lc stack add three >/dev/null; commit three
assert_eq "$(git branch --show-current)" abc-1/three
l=$(orca-lc stack list); assert_contains "$l" "  abc-1/one <- main"; assert_contains "$l" "* abc-1/three <- abc-1/two"
assert_eq "$(grep -c . <<<"$l")" 3 "list: $l"
# A second child of two would fork the stack, and stack_branches only follows one child.
git checkout -q abc-1/two; out=$(orca-lc stack add four 2>&1); assert_status $? 1 "stack add under a child: $out"
assert_eq "$(git branch --list abc-1/four)" "" "no fork branch"; assert_eq "$(git config branch.abc-1/four.orcaParent)" "" "no fork config"
assert_eq "$(git branch --show-current)" abc-1/two; git checkout -q abc-1/three

out=$(orca-lc stack prs 2>&1); assert_status $? 1 "prs without a gate: $out"; assert_contains "$out" "gate"
# A gate on a lower branch says nothing about the branches above it, which prs would push too.
git checkout -q abc-1/two; orca-lc gate >/dev/null
out=$(orca-lc stack prs 2>&1); assert_status $? 1 "prs off the top: $out"; assert_contains "$out" "abc-1/three"
assert_eq "$(git ls-remote --heads origin 'abc-1/*' | wc -l)" 0 "nothing pushed off the top"; git checkout -q abc-1/three
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs failed"
assert_eq "$(base_of abc-1/one)/$(base_of abc-1/two)/$(base_of abc-1/three)" "main/abc-1/one/abc-1/two"
assert_eq "$(git ls-remote --heads origin 'abc-1/*' | wc -l)" 3

squash_merge abc-1/one
orca-lc stack rebase >/dev/null || fail "stack rebase failed"
assert_eq "$(git branch --show-current)" abc-1/three
assert_eq "$(git log --format=%s origin/main..abc-1/two)" two "two holds only its own commit"
assert_eq "$(git log --format=%s origin/main..abc-1/three | tr '\n' ' ')" "three two "
assert_eq "$(git config branch.abc-1/two.orcaParent)" main
assert_eq "$(git config branch.abc-1/one.orcaParent)" "" "merged branch left the stack"
l=$(orca-lc stack list); assert_not_contains "$l" "abc-1/one <-"; assert_contains "$l" "abc-1/two <- main"
# A second run has nothing to do.
s=$(git rev-parse abc-1/two abc-1/three); orca-lc stack rebase >/dev/null; assert_eq "$(git rev-parse abc-1/two abc-1/three)" "$s"

orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs after rebase failed"
assert_eq "$(base_of abc-1/two)/$(base_of abc-1/three)" "main/abc-1/two" "no manual base edits"
assert_eq "$(jq length "$GH_STUB/prs.json")" 3 "no duplicate PRs"
assert_eq "$(git rev-parse origin/abc-1/three)" "$(git rev-parse abc-1/three)" "rebased branches pushed"
# Someone else pushes to three and our fetch picks it up: the lease alone would now overwrite it.
c=$(mktemp -d); git clone -q -b abc-1/three "$(git remote get-url origin)" "$c"
echo theirs > "$c/theirs"; git -C "$c" add theirs;git -C "$c" commit -qm theirs; git -C "$c" push -q origin abc-1/three
git fetch -q origin; theirs=$(git rev-parse origin/abc-1/three)
out=$(orca-lc stack prs 2>&1); assert_status $? 1 "prs over someone else's push: $out"
assert_eq "$(git ls-remote origin refs/heads/abc-1/three | cut -f1)" "$theirs" "their push kept"
# The top PR merges: rebase drops it from the stack, and prs carries on with the rest.
jq 'map(if .headRefName=="abc-1/three" then .state="MERGED" else . end)' "$GH_STUB/prs.json" > "$GH_STUB/t" && mv "$GH_STUB/t" "$GH_STUB/prs.json"
orca-lc stack rebase >/dev/null || fail "stack rebase after the top merged failed"
assert_eq "$(git branch --show-current)" abc-1/two; assert_eq "$(git config branch.abc-1/three.orcaParent)" "" "merged top left the stack"
orca-lc gate >/dev/null; out=$(orca-lc stack prs 2>&1) || fail "stack prs after the top merged failed: $out"

# ---- every PR merged: nothing to rebase, stay on the branch, point at the next step (#191)
merge_all() { jq 'map(.state="MERGED")' "$GH_STUB/prs.json" > "$GH_STUB/t" && mv "$GH_STUB/t" "$GH_STUB/prs.json"; }
# Linked worktree: the main checkout holds main, so a checkout of main there would fail.
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git","ticketPattern":"ABC-[0-9]+"}'); cd "$r" || exit 1
w="$(dirname "$r")/ABC-8"; git worktree add -q "$w" -b abc-8/work; cd "$w" || exit 1
commit work; orca-lc stack add two >/dev/null; commit two
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs in a worktree failed"; merge_all
out=$(orca-lc stack rebase 2>&1); assert_status $? 0 "fully merged rebase in a worktree: $out"
assert_contains "$out" "stack fully merged: nothing to rebase"; assert_contains "$out" "next: orca-lc worktree down ABC-8"
# Each merged branch still says so, before the fully merged lines.
assert_eq "$(head -3 <<<"$out")" "abc-8/work merged; local branch kept
abc-8/two merged; local branch kept
stack fully merged: nothing to rebase" "merged lines first: $out"
assert_eq "$(git branch --show-current)" abc-8/two "worktree stays on the merged branch"
assert_eq "$(git config --get-regexp '^branch\.abc-8/.*\.orcaparent$')" "" "no stack config left"
# Main checkout: the same stack, and the next step is the base checkout.
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git","ticketPattern":"ABC-[0-9]+"}'); cd "$r" || exit 1
git checkout -q -b abc-9/work; commit work; orca-lc stack add two >/dev/null; commit two
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs in the main checkout failed"; merge_all
out=$(orca-lc stack rebase 2>&1); assert_status $? 0 "fully merged rebase in the main checkout: $out"
assert_contains "$out" "stack fully merged: nothing to rebase"; assert_contains "$out" "next: git checkout main"
assert_eq "$(git branch --show-current)" abc-9/two "main checkout stays on the merged branch"
assert_eq "$(git config --get-regexp '^branch\.abc-9/.*\.orcaparent$')" "" "no stack config left in the main checkout"
# A worktree made by hand, outside any ticket's wt_dir: worktree down would not find it, so git removes it.
# Its path has a space: the hint quotes it, so it pastes as one argument.
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git","ticketPattern":"ABC-[0-9]+"}'); cd "$r" || exit 1
w="$(dirname "$r")/else where"; git worktree add -q "$w" -b work; cd "$w" || exit 1
commit work; orca-lc stack add two >/dev/null; commit two
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs in a hand-made worktree failed"; merge_all
out=$(orca-lc stack rebase 2>&1); assert_status $? 0 "fully merged rebase in a hand-made worktree: $out"
assert_contains "$out" "next: git worktree remove $(dirname "$(pwd -P)")/else\\ where"; assert_not_contains "$out" "worktree down"

# ---- a hand-rebase leaves orcaParentTip stale: the upstream falls back to the old parent branch
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git"}'); cd "$r" || exit 1
git checkout -q -b abc-3/one; commit one; echo fixup >> one; git commit -qam "one fixup"
orca-lc stack add two >/dev/null; commit two
# Review rewrites one's history (its first commit amended), then two is moved by hand.
git checkout -q abc-3/one; old=$(git rev-parse HEAD); git reset -q --hard HEAD~2
echo amended > one; git add one; git commit -qm one; echo fixup >> one; git commit -qam "one fixup"
git rebase -q --onto abc-3/one "$old" abc-3/two
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs after hand-rebase failed"
squash_merge abc-3/one
out=$(orca-lc stack rebase 2>&1) || fail "stack rebase with a stale tip failed: $out"
assert_eq "$(git log --format=%s origin/main..abc-3/two)" two "two holds only its own commit after a hand-rebase"

# ---- one gains a commit and two is rebased onto it by hand: the old tip is still an ancestor, but stale
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git"}'); cd "$r" || exit 1
git checkout -q -b abc-4/one; printf 'l1\nA\nl3\n' > f; git add f; git commit -qm A
orca-lc stack add two >/dev/null; commit two
git checkout -q abc-4/one; printf 'l1\nB\nl3\n' > f; git commit -qam B
git checkout -q abc-4/two; git rebase -q abc-4/one
# Review fixes B's line before the squash: replaying B from the old tip would conflict with it.
git checkout -q abc-4/one; printf 'l1\nB-fixed\nl3\n' > f; git commit -qam "B fixup"; git checkout -q abc-4/two
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null || fail "stack prs before a stale-ancestor rebase failed"
squash_merge abc-4/one
out=$(orca-lc stack rebase 2>&1) || { fail "stack rebase with a stale ancestor tip failed: $out"; git rebase --abort 2>/dev/null; }
assert_eq "$(git log --format=%s origin/main..abc-4/two)" two "two holds only its own commit after the parent grew"

# ---- abc-12/x can't sit next to a branch named abc-12: add fails before writing any stack config
r=$(new_repo '{"project":"p","gate":"true","stackTool":"git"}'); cd "$r" || exit 1
git checkout -q -b abc-12; commit one
out=$(orca-lc stack add x 2>&1); assert_status $? 1 "stack add over a ref clash: $out"
assert_eq "$(git config --get-regexp '^branch\..*\.orcaparent')" "" "no stack config left behind"
assert_eq "$(git branch --show-current)" abc-12

# ---- gh stack installed: orca-lc delegates
GH_STUB=$(mktemp -d); echo "gh stack  github/gh-stack  v1.0.0" > "$GH_STUB/extensions"
r=$(new_repo '{"project":"p","gate":"true"}'); cd "$r" || exit 1
git checkout -q -b abc-2/one; commit one
# gh stack view failing for another reason (not exit 2) must not start a stack.
touch "$GH_STUB/view-fails"; out=$(orca-lc stack add two 2>&1); assert_status $? 1 "stack add when view fails: $out"
assert_not_contains "$(cat "$GH_STUB/calls")" "stack init"; rm "$GH_STUB/view-fails"
orca-lc stack add two >/dev/null || fail "native stack add failed"; assert_eq "$(git branch --show-current)" abc-2/two
orca-lc stack add three >/dev/null; orca-lc stack list >/dev/null
# Off the top, prs goes to the top through gh stack and stops before submitting what the gate didn't cover.
echo abc-2/three > "$GH_STUB/top"; git checkout -q abc-2/two; orca-lc gate >/dev/null
out=$(orca-lc stack prs 2>&1); assert_status $? 1 "native prs off the top: $out"; assert_contains "$out" "abc-2/three"
assert_not_contains "$(cat "$GH_STUB/calls")" "stack submit"; assert_eq "$(git branch --show-current)" abc-2/three
orca-lc gate >/dev/null; orca-lc stack prs >/dev/null; orca-lc stack rebase >/dev/null
c=$(grep '^stack' "$GH_STUB/calls")
# One init that creates two along with it: no window where init succeeded and add failed.
assert_contains "$c" "stack init --base main abc-2/one abc-2/two"; assert_eq "$(grep -c '^stack init' <<<"$c")" 1 "init once: $c"
assert_not_contains "$c" "stack add abc-2/two"; assert_contains "$c" "stack add abc-2/three"
assert_contains "$c" "stack view --short"; assert_contains "$c" "stack submit --auto"; assert_contains "$c" "stack rebase"
assert_not_contains "$(cat "$GH_STUB/calls")" "pr create"
