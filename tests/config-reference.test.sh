# docs/configuration.md documents every config key (#20): its table names exactly the top-level keys of
# orca.example.json, and every key bin/orca-lc or a hook reads by name from .orca/config.json is in it.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
doc="$ORCA_SRC/docs/configuration.md"
# First cell of each table row under "## Keys", every backticked key in it, reduced to its top level (claude.mcp -> claude).
ref=$(awk '/^## /{on = ($0 == "## Keys")} on && /^\| `/' "$doc" | cut -d'|' -f2 | grep -oE '`[A-Za-z][A-Za-z0-9.]*`' | tr -d '`' | cut -d. -f1 | sort -u)
ex=$(jq -r 'keys_unsorted[]' "$ORCA_SRC/orca.example.json" | sort -u)
# In bin/orca-lc: cfg '.<key>', and the key named to cfg_list, stack_check or stack_run (comment lines skipped).
# In the hooks: a jq filter on a line that reads .orca/config.json, and orca-lc config <key>.
read=$( { grep -oE "cfg '\.[A-Za-z][A-Za-z0-9]*" "$ORCA_SRC/bin/orca-lc" | sed "s/^cfg '\.//"
  grep -vE '^[[:space:]]*#' "$ORCA_SRC/bin/orca-lc" | grep -oE '(cfg_list|stack_check|stack_run "[^"]*" "[^"]*") [A-Za-z][A-Za-z0-9]*' | awk '{print $NF}'
  grep -hE '\.orca/config\.json' "$ORCA_SRC"/hooks/*.sh | grep -oE "jq [^|]*'\.[A-Za-z][A-Za-z0-9]*" | grep -oE "'\.[A-Za-z][A-Za-z0-9]*$" | tr -d "'."
  grep -hoE 'orca-lc config [A-Za-z][A-Za-z0-9]*' "$ORCA_SRC"/hooks/*.sh | cut -d' ' -f3; } | sort -u)
[ "$(wc -l <<<"$ex")" -ge 30 ] || fail "orca.example.json: expected 30+ keys, got: $ex"
[ "$(wc -l <<<"$read")" -ge 15 ] || fail "expected 15+ keys read by the code, got: $read"
for k in $(comm -23 <(echo "$ex") <(echo "$ref")); do fail "key $k is in orca.example.json but not in docs/configuration.md"; done
for k in $(comm -13 <(echo "$ex") <(echo "$ref")); do fail "key $k is in docs/configuration.md but not in orca.example.json"; done
for k in $(comm -23 <(echo "$read") <(echo "$ref")); do fail "key $k is read by the code but not in docs/configuration.md"; done
# The hook keys are found at all: a change in how hooks read the config must not empty that part silently.
for k in testGlob sourceGlob leakCheck toolAdvice; do grep -qx "$k" <<<"$read" || fail "hook key $k not found by the read scan"; done
# Likewise the keys bin/orca-lc reads through cfg_list, stack_check and stack_run.
for k in linkPaths envFiles stackUp stackDown migrateCommand; do grep -qx "$k" <<<"$read" || fail "helper-read key $k not found by the read scan"; done
