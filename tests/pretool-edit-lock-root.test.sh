# pretool.sh test-edit lock matches testGlob against the path relative to the file's Orca root, so a
# directory above the repo never makes its files tests (#141).
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
temp_dir T
T=$(cd -P "$T" && pwd -P)
# mk_repo <dir> <testGlob> -> an Orca repo at dir with one commit and src/ and tests/ dirs; test lock off.
mk_repo() {
  git init -q -b main "$1"; mkdir -p "$1/.orca" "$1/src" "$1/tests"
  jq -cn --arg g "$2" '{project:"proj",gate:"true",testGlob:$g}' > "$1/.orca/config.json"
  : > "$1/src/a.sh"; : > "$1/tests/x.sh"
  git -C "$1" add -A; git -C "$1" commit -qm seed
}
lock() { (cd "$1" && orca-lc test-lock "$2" >/dev/null); }
payload() { jq -n --arg t "$1" --arg c "$2" --arg f "$3" '{tool_name:$t, cwd:$c, tool_input:{file_path:$f}}'; }
# edit <tool> <cwd> <file_path> -> the hook's exit status
edit() { payload "$@" | bash "$ORCA_SRC/hooks/pretool.sh" >/dev/null 2>&1; echo $?; }

glob='[/\\]tests[/\\]'
P="$T/tests/proj"; mk_repo "$P" "$glob"

# A repo under a parent named tests/: only its own tests/ is guarded.
for t in Edit Write MultiEdit; do
  assert_eq "$(edit $t "$P" "$P/src/a.sh")" 0 "$t: src/a.sh in a repo under tests/ passes"
  assert_eq "$(edit $t "$P" "$P/tests/x.sh")" 2 "$t: tests/x.sh in a repo under tests/ blocked"
done

# Relative file_path against the payload cwd.
assert_eq "$(edit Edit "$P" "src/a.sh")" 0 "relative src/a.sh passes"
assert_eq "$(edit Edit "$P" "tests/x.sh")" 2 "relative tests/x.sh blocked"

# Through a symlinked directory pointing at the repo.
ln -s "$P" "$T/w"
assert_eq "$(edit Edit "$T" "$T/w/src/a.sh")" 0 "w/src/a.sh through a dir link passes"
assert_eq "$(edit Edit "$T" "$T/w/tests/x.sh")" 2 "w/tests/x.sh through a dir link blocked"

# A linked worktree under tests/, with no marker of its own.
git -C "$P" worktree add -q -b wt "$T/tests/wt"
assert_eq "$(edit Edit "$T/tests/wt" "$T/tests/wt/src/a.sh")" 0 "worktree under tests/: src/a.sh passes"
assert_eq "$(edit Edit "$T/tests/wt" "$T/tests/wt/tests/x.sh")" 2 "worktree under tests/: tests/x.sh blocked"

# A glob anchored to the repo root now matches.
R="$T/tests/anch"; mk_repo "$R" '^tests/'; mkdir -p "$R/src/tests"
assert_eq "$(edit Edit "$R" "$R/tests/x.sh")" 2 "^tests/: tests/x.sh blocked"
assert_eq "$(edit Edit "$R" "$R/src/tests/x.sh")" 0 "^tests/: src/tests/x.sh passes"

# init_langs' language-free default, repo under a parent named spec/.
dflt='(^|[/\\])(tests?|__tests__|spec)[/\\]|[._-](test|spec)\.[^/\\]*$|(^|[/\\])test_[^/\\]*$'
S="$T/spec/proj"; mk_repo "$S" "$dflt"
assert_eq "$(edit Edit "$S" "$S/src/a.sh")" 0 "default glob, repo under spec/: src/a.sh passes"
assert_eq "$(edit Edit "$S" "$S/tests/x.sh")" 2 "default glob, repo under spec/: tests/x.sh blocked"

# Unlocked, the repo's own tests/ is editable.
lock "$P" on
assert_eq "$(edit Edit "$P" "$P/tests/x.sh")" 0 "test-lock on: tests/x.sh passes"
lock "$P" off
