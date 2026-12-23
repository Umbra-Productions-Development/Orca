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
# A repo under a Tests directory: case is ignored only below the repo root, so the root's Tests never matches the glob.
up=$(new_repo '{"project":"proj","gate":"true","testGlob":"[/\\\\]tests[/\\\\]"}')
mkdir "${up%/*}/Tests"; mv "$up" "${up%/*}/Tests/repo"; up=${up%/*}/Tests/repo
mkdir -p "$up/src" "$up/tests"; : > "$up/src/a.sh"; : > "$up/tests/a.sh"
edit "$up" Edit "$up/src/a.sh"; assert_status $st 0 "repo under a Tests dir, existing non-test file: allowed"
edit "$up" Edit "$up/tests/a.sh"; assert_status $st 2 "repo under a Tests dir, test file: blocked"
if [ -e "$base/src/A.TEST.SH" ]; then
  for t in Edit Write MultiEdit; do
    edit "$base" "$t" "$base/src/a.TEST.sh"
    assert_status $st 2 "$t on a case-variant basename of a test file: blocked"
    assert_contains "$err" "test file edit blocked" "$t on a case-variant basename: reason on stderr"
    edit "$dir" "$t" "$dir/TESTS/a.sh"
    assert_status $st 2 "$t on a case-variant test dir: blocked"
    assert_contains "$err" "test file edit blocked" "$t on a case-variant test dir: reason on stderr"
  done
  edit "$up" Edit "$up/TESTS/a.sh"; assert_status $st 2 "repo under a Tests dir, case-variant test dir: blocked"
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
