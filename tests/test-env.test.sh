# tests/lib.sh clears the calling session's ORCA_* and HERDR_* variables, keeps ORCA_TEST_TMP, sets HERDR_ENV=0 (#302)

# lib.sh makes $ORCA_TEST_TMP/home, so the dir handed in is fresh and empty.
d=$(mktemp -d)
out=$(env ORCA_TICKET=abc-1 ORCA_ROLE=apply ORCA_WORKTREE=/x ORCA_FOO=1 HERDR_SOCKET_PATH=/x HERDR_PANE_ID=p \
  ORCA_TEST_TMP="$d" bash -c '. "$1/tests/lib.sh"; compgen -e; echo "HERDR_ENV=$HERDR_ENV TMP=$ORCA_TEST_TMP"' _ "$ORCA_SRC")
for v in ORCA_TICKET ORCA_ROLE ORCA_WORKTREE ORCA_FOO HERDR_SOCKET_PATH HERDR_PANE_ID; do
  if grep -qx -- "$v" <<<"$out"; then fail "$v survives sourcing lib.sh"; fi
done
grep -qx ORCA_TEST_TMP <<<"$out" || fail "ORCA_TEST_TMP is no longer exported"
assert_contains "$out" "HERDR_ENV=0 TMP=$d" "HERDR_ENV=0 and ORCA_TEST_TMP kept"
