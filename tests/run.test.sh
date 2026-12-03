# tests/run.sh itself: stdin, the per-file limit, durations. Fixtures live under $TMPDIR, never in tests/,
# so the outer run never picks them up; each nested run.sh makes its own temp dir under this TMPDIR.
fx="$TMPDIR/fx"; mkdir "$fx"
runner() { "$ORCA_SRC/tests/run.sh" "$@" 2>&1; }
printf 'true\n' > "$fx/pass.test.sh"

# 1. A test file gets stdin from /dev/null: a read sees EOF, not the caller's input.
# shellcheck disable=SC2016
printf '%s\n' 'if read -r x; then fail "read '\''$x'\''"; fi' > "$fx/stdin.test.sh"
out=$(echo data | runner "$fx/stdin.test.sh"); assert_status $? 0 "a test reading stdin got the caller's input: $out"

have_timeout=; command -v timeout >/dev/null || command -v gtimeout >/dev/null && have_timeout=1

# 2. A file past ORCA_TEST_TIMEOUT is stopped and named.
if [ -n "$have_timeout" ]; then
  printf 'sleep 30\n' > "$fx/hang.test.sh"
  start=$SECONDS; out=$(ORCA_TEST_TIMEOUT=1 runner "$fx/hang.test.sh"); rc=$?
  [ "$rc" != 0 ] || fail "a hung file passed"
  [ $((SECONDS - start)) -lt 15 ] || fail "a hung file held the run $((SECONDS - start))s past a 1s limit"
  assert_contains "$out" "FAIL: hang.test.sh timed out after 1s"
else
  echo "  note: neither timeout nor gtimeout on PATH, timeout case skipped"
fi

# 3. A file exiting 124 on its own, before the limit, fails with the generic line.
printf 'exit 124\n' > "$fx/own124.test.sh"
out=$(ORCA_TEST_TIMEOUT=30 runner "$fx/own124.test.sh"); assert_status $? 1
assert_contains "$out" "failed asserts, or exited before its end"; assert_not_contains "$out" "timed out"

# 4. Each file that ran gets its duration; the summary line gets the total.
out=$(runner "$fx/pass.test.sh"); assert_status $? 0
assert_contains "$out" "  took "
last=$(tail -1 <<<"$out"); [[ "$last" == "1/1 test files passed in "*s ]] || fail "summary line without a total: $last"

# Cases 5 and 7 need a PATH without timeout. On Git Bash (MSYS, MINGW, Cygwin) no_timeout_path cannot build one:
# its commands are bash.exe, mkdir.exe, … and ln -s copies them away from msys-2.0.dll; Git Bash ships its own timeout.
case $(uname -s) in MINGW*|MSYS*|CYGWIN*) win=1;; *) win=;; esac
[ -z "$win" ] || echo "  note: Git Bash, cases 5 and 7 skipped: no_timeout_path cannot copy bash.exe and its dll"

# 5. With no timeout or gtimeout on PATH, files run without a limit after one notice.
# A PATH with only what run.sh and lib.sh call, timeout and gtimeout left out.
if [ -z "$win" ]; then
  nt="$TMPDIR/notimeout"; no_timeout_path "$nt" bash dirname basename mkdir mktemp realpath rm chmod
  out=$(PATH="$nt" runner "$fx/pass.test.sh"); assert_status $? 0 "no-timeout run failed: $out"
  assert_contains "$out" "no timeout or gtimeout on PATH"
fi

# 6. A limit that is not whole seconds is an error before any file runs.
out=$(ORCA_TEST_TIMEOUT=abc runner "$fx/pass.test.sh"); assert_status $? 2
assert_contains "$out" "ORCA_TEST_TIMEOUT must be whole seconds, got 'abc'"; assert_not_contains "$out" "== pass.test.sh"

# 7. ORCA_TEST_TIMEOUT=0 sets no limit, and so no notice even without timeout on PATH.
if [ -z "$win" ]; then
  out=$(ORCA_TEST_TIMEOUT=0 PATH="$nt" runner "$fx/pass.test.sh"); assert_status $? 0 "no-limit run failed: $out"
  assert_not_contains "$out" "no timeout or gtimeout"
fi

# 8. A named file that is not *.test.sh is skipped, never sourced: lib.sh or run.sh itself, as test-affected
# may pass them, would recurse. The fixture fails if it runs; it is never run.sh itself, so a broken skip cannot recurse.
printf 'exit 1\n' > "$fx/helper.sh"
out=$(runner "$fx/helper.sh" "$fx/pass.test.sh"); assert_status $? 0 "a non-test file ran: $out"
assert_contains "$out" "skipped: not a *.test.sh file"; assert_contains "$out" "1/1 test files passed"
