# tests/lib.sh clears the calling session's ORCA_* and HERDR_* variables, keeps the suite's ORCA_TEST_* ones, sets HERDR_ENV=0 (#302)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }

# lib.sh makes $ORCA_TEST_TMP/home, so the dir handed in is fresh and empty.
temp_dir d
out=$(env ORCA_TICKET=abc-1 ORCA_ROLE=apply ORCA_WORKTREE=/x ORCA_FOO=1 HERDR_SOCKET_PATH=/x HERDR_PANE_ID=p \
  ORCA_TEST_FOO=1 ORCA_TEST_TMP="$d" \
  bash -c '. "$1/tests/lib.sh"; compgen -e; echo "HERDR_ENV=$HERDR_ENV TMP=$ORCA_TEST_TMP FOO=$ORCA_TEST_FOO"' _ "$ORCA_SRC")
for v in ORCA_TICKET ORCA_ROLE ORCA_WORKTREE ORCA_FOO HERDR_SOCKET_PATH HERDR_PANE_ID; do
  if grep -qx -- "$v" <<<"$out"; then fail "$v survives sourcing lib.sh"; fi
done
# run.sh's ORCA_TEST_REAL_HOME, ORCA_TEST_ROOT and ORCA_TEST_TOKEN reach the child from this file's env (#347).
for v in ORCA_TEST_TMP ORCA_TEST_FOO ORCA_TEST_REAL_HOME ORCA_TEST_ROOT ORCA_TEST_TOKEN; do grep -qx "$v" <<<"$out" || fail "$v is no longer exported"; done
assert_contains "$out" "HERDR_ENV=0 TMP=$d FOO=1" "HERDR_ENV=0, ORCA_TEST_TMP and ORCA_TEST_FOO kept"
