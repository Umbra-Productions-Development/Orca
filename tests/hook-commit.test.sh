# pretool.sh suggests notifying the committed tree's ticket, and nothing when it has none (#34)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
hook() { hook_json Bash "$1" "$2" s-commit | bash "$ORCA_SRC/hooks/pretool.sh" 2>/dev/null; }
r=$(new_repo); d=$(dirname "$r")
git -C "$r" worktree add -q -b feat/abc-12-thing "$d/wt"
export ORCA_ROLE=apply
for w in "$r" "$d/wt"; do (cd "$w" && CLAUDE_SESSION_ID=s-commit orca-lc name --set >/dev/null); done   # main's identity ticket falls back to "proj"

assert_eq "$(cd "$r" && orca-lc ticket)" "" "no ticket on main"
assert_eq "$(cd "$d/wt" && orca-lc ticket)" abc-12
assert_eq "$(hook "$r" 'git commit -m x')" "" "no ticket on the branch: no advice"
assert_not_contains "$(hook "$r" 'git commit -m x')" "notify proj"
assert_contains "$(hook "$d/wt" 'git commit -m x')" "orca-lc notify abc-12 --role orchestrator"
assert_contains "$(hook "$d/wt" $'cat > notes <<EOF\ngit commit -m x\nEOF')" "orca-lc notify abc-12 --role orchestrator" "a heredoc body line is a commit, as on main"
assert_contains "$(hook "$r" "git -C $d/wt commit -am x")" "orca-lc notify abc-12 --role orchestrator" "ticket from the -C target"
assert_eq "$(hook "$d/wt" "cd $r && git commit -m x")" "" "cd into a tree without a ticket: no advice"
# a commit only the new reading finds, outside any Orca repo, does not hide the one main reports (#9, PR #144 review)
mkdir "$d/plain"
assert_contains "$(hook "$d/wt" "bash -c \$'git -C ../plain commit -m x'; git commit -m y")" "orca-lc notify abc-12 --role orchestrator" "main's commit target is still reported"
# a commit whose dir the new reading cannot settle is reported for the Orca tree among its candidates (#204)
assert_contains "$(hook "$d/wt" 'false && cd /tmp; git commit -m x')" "orca-lc notify abc-12 --role orchestrator" "an uncertain cd leaves the commit's tree a candidate"
unset ORCA_ROLE; s=$(new_repo); git -C "$s" checkout -q -b feat/abc-13
assert_eq "$(hook "$s" 'git commit -m x')" "" "a plain session gets no advice"
