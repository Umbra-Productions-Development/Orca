# peers and notify find sessions when the repo path has a space (#238): a main checkout and a worktree
# under "my projects", against a fake herdr whose agents sit in each.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
lc="$ORCA_SRC/bin/orca-lc"
temp_dir tmp; mkdir -p "$tmp/my projects"; base=$(cd "$tmp/my projects" && pwd -P)
main="$base/main"; wt="$base/ABC-1"; H="$tmp/h"; mkdir -p "$main/.orca" "$H" "$tmp/bin"
git -C "$main" init -q && git -C "$main" commit -q --allow-empty -m init
git -C "$main" worktree add -q -b abc-1 "$wt"
echo '{"ticketPattern":"ABC-[0-9]+"}' >"$main/.orca/config.json"
jq -n --arg m "$(native "$main")" --arg w "$(native "$wt")" '[
  {name:"abc1-orchestrator", agent_status:"idle", pane_id:"p1", tab_id:"t1", cwd:$m, agent_session:{value:"sid-orch"}},
  {name:"abc1-propose", agent_status:"idle", pane_id:"p2", tab_id:"t2", cwd:$w, agent_session:{value:"sid-prop"}}]' >"$H/agents"
: >"$H/log"

# Fake herdr: agent list returns $H/agents; agent prompt logs its target.
cat >"$tmp/bin/herdr" <<EOF
#!/usr/bin/env bash
H="$H"
EOF
cat >>"$tmp/bin/herdr" <<'EOF'
case "$1 $2" in
  "agent list") jq '{result:{agents:.}}' "$H/agents";;
  "agent prompt") echo "prompt $3" >>"$H/log";;
  *) :;;
esac
EOF
chmod +x "$tmp/bin/herdr"
export PATH="$tmp/bin:$PATH" HERDR_ENV=1 HERDR_PANE_ID=p1

out=$(cd "$main" && "$lc" peers 2>&1)
assert_contains "$out" abc1-orchestrator "peers misses the main checkout's session: $out"
assert_contains "$out" abc1-propose "peers misses the worktree's session: $out"

out=$(cd "$main" && "$lc" notify abc1-propose "x" 2>&1)
assert_contains "$out" "sent to" "notify by name: $out"
assert_eq "$(cat "$H/log")" "prompt abc1-propose" "notify by name reached: $(cat "$H/log")"

: >"$H/log"
out=$(cd "$main" && "$lc" notify ABC-1 --role propose "x" 2>&1)
assert_contains "$out" "sent to" "notify by ticket with --role: $out"
assert_eq "$(cat "$H/log")" "prompt abc1-propose" "notify by ticket reached: $(cat "$H/log")"
