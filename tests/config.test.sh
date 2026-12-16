# orca-lc config reads keys from .orca/config.json
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
r=$(new_repo '{"project":"demo","gate":"true"}')
assert_eq "$(cd "$r" && orca-lc config project)" demo
assert_eq "$(cd "$r" && orca-lc config missing)" ""
