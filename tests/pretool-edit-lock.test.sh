# pretool.sh test-file edit lock: Edit and Write on a testGlob path are refused until test-lock on (#17)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
hook="$ORCA_SRC/hooks/pretool.sh"
r=$(new_repo '{"project":"proj","gate":"true","testGlob":"[/\\\\]tests[/\\\\]"}')
edit() { err=$(F=$3 payload PreToolUse "$1" "{tool_name: \"$2\"}" '{tool_input: {file_path: $ENV.F, old_string: "a", new_string: "b", content: "b"}}' \
  | bash "$hook" 2>&1 >/dev/null); st=$?; }

for t in Edit Write; do
  edit "$r" "$t" "$r/tests/a.test.sh"
  assert_status $st 2 "$t on a test file: blocked"
  assert_contains "$err" "test file edit blocked" "$t on a test file: reason on stderr"
  edit "$r" "$t" "$r/src/main.sh"
  assert_status $st 0 "$t on a non-test file: allowed"
done

(cd "$r" && orca-lc test-lock on >/dev/null)
for t in Edit Write; do edit "$r" "$t" "$r/tests/a.test.sh"; assert_status $st 0 "$t with test-lock on: allowed"; done

temp_dir plain; git init -q "$plain"
edit "$plain" Edit "$plain/tests/a.test.sh"; assert_status $st 0 "outside an Orca repo: allowed"

# A case-variant name of an existing test file on a case-insensitive filesystem edits that test (#229). Each repo's
# glob is case-sensitive and matches only one part of the path, so the basename and a directory are each tested alone.
base=$(new_repo '{"project":"proj","gate":"true","testGlob":"\\.test\\.sh$"}')
dir=$(new_repo '{"project":"proj","gate":"true","testGlob":"[/\\\\]tests[/\\\\]"}')
mkdir -p "$base/src" "$dir/tests"; : > "$base/src/a.test.sh"; : > "$dir/tests/a.sh"
# Repos under a Tests directory: case is ignored only below the repo root, so the root's Tests never matches the glob,
# whether the glob matches the root alone (up) or needs the part below it too (span).
under_tests() { # <repo> <name>: move the repo to <its dir>/Tests/<name>, add src/a.sh and tests/a.sh, print the new path
  local d=${1%/*}/Tests/$2; mkdir -p "${1%/*}/Tests"; mv "$1" "$d"; mkdir -p "$d/src" "$d/tests"; : > "$d/src/a.sh"; : > "$d/tests/a.sh"
  echo "$d"
}
up=$(under_tests "$(new_repo '{"project":"proj","gate":"true","testGlob":"[/\\\\]tests[/\\\\]"}')" up)
span=$(under_tests "$(new_repo '{"project":"proj","gate":"true","testGlob":"[/\\\\]tests[/\\\\].*\\.sh$"}')" span)
if [ -e "$base/src/A.TEST.SH" ]; then
  for t in Edit Write MultiEdit; do
    edit "$base" "$t" "$base/src/a.TEST.sh"
    assert_status $st 2 "$t on a case-variant basename of a test file: blocked"
    assert_contains "$err" "test file edit blocked" "$t on a case-variant basename: reason on stderr"
    edit "$dir" "$t" "$dir/TESTS/a.sh"
    assert_status $st 2 "$t on a case-variant test dir: blocked"
    assert_contains "$err" "test file edit blocked" "$t on a case-variant test dir: reason on stderr"
    # The repo root typed in another case than git spells it: the part below the root is still found.
    edit "$base" "$t" "${base%/*}/REPO/src/a.TEST.sh"
    assert_status $st 2 "$t on a case-variant basename under a case-variant root: blocked"
    edit "$dir" "$t" "${dir%/*}/REPO/TESTS/a.sh"
    assert_status $st 2 "$t on a case-variant test dir under a case-variant root: blocked"
  done
  for r2 in "$up" "$span"; do
    edit "$r2" Edit "$r2/TESTS/a.sh"; assert_status $st 2 "repo under a Tests dir (${r2##*/}), case-variant test dir: blocked"
  done
  (cd "$base" && orca-lc test-lock on >/dev/null); (cd "$dir" && orca-lc test-lock on >/dev/null)
  for t in Edit Write MultiEdit; do
    edit "$base" "$t" "$base/src/a.TEST.sh"; assert_status $st 0 "$t on a case-variant basename with test-lock on: allowed"
    edit "$dir" "$t" "$dir/TESTS/a.sh"; assert_status $st 0 "$t on a case-variant test dir with test-lock on: allowed"
  done
else
  echo "  SKIP: case-sensitive filesystem; case-variant cases skipped"
  # Case-sensitive: a.TEST.sh is its own file, never the test, so the case-sensitive glob decides as before,
  # whether the name is missing or exists beside the test.
  edit "$base" Edit "$base/src/b.TEST.sh"; assert_status $st 0 "case-sensitive fs, missing case-variant name: allowed"
  : > "$base/src/a.TEST.sh"
  edit "$base" Edit "$base/src/a.TEST.sh"; assert_status $st 0 "case-sensitive fs, existing case-variant file: allowed"
fi
for r2 in "$up" "$span"; do
  edit "$r2" Edit "$r2/src/a.sh"; assert_status $st 0 "repo under a Tests dir (${r2##*/}), existing non-test file: allowed"
  edit "$r2" Edit "$r2/tests/a.sh"; assert_status $st 2 "repo under a Tests dir (${r2##*/}), test file: blocked"
done
