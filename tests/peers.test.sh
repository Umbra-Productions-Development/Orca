# orca-lc peers and notify find sessions whose cwd is a worktree root or a directory under one (#270):
# a "/" boundary (ABC-1 never claims ABC-10 or ABC-1x), the longest root wins for a worktree nested in the
# main checkout, and dir is the worktree's name so ticket targeting reaches subdirectory sessions.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
lc="$ORCA_SRC/bin/orca-lc"
temp_dir tmp
main="$tmp/main"; H="$tmp/h"; mkdir -p "$main/.orca" "$H" "$tmp/bin"
git -C "$main" init -q && git -C "$main" commit -q --allow-empty -m init
echo '{"ticketPattern":"ABC-[0-9]+"}' >"$main/.orca/config.json"
git -C "$main" worktree add -q -b abc-1 "$tmp/ABC-1"
git -C "$main" worktree add -q -b abc-10 "$tmp/ABC-10"
git -C "$main" worktree add -q -b abc-2 "$main/nested/ABC-2"
git -C "$main" worktree add -q -b abc-3 "$tmp/ABC-3 wip"
# Paths as git prints them, so they compare equal to repo_wts on Git Bash too.
w1=$(native "$tmp/ABC-1"); w10=$(native "$tmp/ABC-10"); w2=$(native "$main/nested/ABC-2"); w3=$(native "$tmp/ABC-3 wip")
mkdir -p "$tmp/ABC-1/docs" "$tmp/ABC-10/docs" "$main/nested/ABC-2/src" "$tmp/ABC-1x"

jq -n --arg w1 "$w1" --arg w10 "$w10" --arg w2 "$w2" --arg w3 "$w3" '[
  {name:"abc1-orchestrator", agent_status:"idle", cwd:$w1,                pane_id:"p1", tab_id:"t1", agent_session:{value:"sidroot"}},
  {name:"abc1-propose",      agent_status:"idle", cwd:($w1+"/docs"),      pane_id:"p2", tab_id:"t2", agent_session:{value:"sidsub"}},
  {name:"abc10-apply",       agent_status:"idle", cwd:$w10,               pane_id:"p3", tab_id:"t3", agent_session:{value:"sidten"}},
  {name:"abc10-propose",     agent_status:"blocked", cwd:($w10+"/docs"), pane_id:"p6", tab_id:"t6", agent_session:{value:"sidblock"}},
  {name:"abc2-review",       agent_status:"idle", cwd:($w2+"/src"),       pane_id:"p4", tab_id:"t4", agent_session:{value:"sidnest"}},
  {name:"abc3-apply",        agent_status:"idle", cwd:$w3,                pane_id:"p7", tab_id:"t7", agent_session:{value:"sidspace"}},
  {name:"other",             agent_status:"idle", cwd:($w1+"x"),          pane_id:"p5", tab_id:"t5", agent_session:{value:"sidother"}}
]' >"$H/agents"
: >"$H/log"

# Fake herdr: agent list answers from $H/agents; agent prompt is logged.
cat >"$tmp/bin/herdr" <<EOF
#!/usr/bin/env bash
H="$H"
EOF
cat >>"$tmp/bin/herdr" <<'EOF'
case "$1 ${2:-}" in
  "agent list") jq '{result:{agents:.}}' "$H/agents";;
  "agent prompt") echo "prompt $3" >>"$H/log";;
  *) :;;
esac
EOF
chmod +x "$tmp/bin/herdr"
export PATH="$tmp/bin:$PATH" HERDR_ENV=1

# line <name> -> the name's line of `orca-lc peers`, run from the main checkout
out=$(cd "$main" && "$lc" peers)
line() { grep -E "  $1  " <<<"$out"; }

echo "-- peers lists subdirectory sessions"
assert_eq "$(line abc1-propose)" "  sidsub  abc1-propose  idle  ABC-1  " "abc1-propose not listed with dir ABC-1: $out"
assert_eq "$(line abc1-orchestrator)" "  sidroot  abc1-orchestrator  idle  ABC-1  " "abc1-orchestrator not listed with dir ABC-1: $out"

echo "-- directory boundary"
assert_eq "$(line abc10-apply)" "  sidten  abc10-apply  idle  ABC-10  " "abc10-apply not listed with dir ABC-10: $out"
assert_not_contains "$out" "other" "a session outside every worktree is listed: $out"

echo "-- nested worktree"
assert_eq "$(line abc2-review)" "  sidnest  abc2-review  idle  ABC-2  " "abc2-review not listed with dir ABC-2: $out"

echo "-- worktree path with a space"
assert_eq "$(line abc3-apply)" "  sidspace  abc3-apply  idle  ABC-3 wip  " "abc3-apply not listed with dir 'ABC-3 wip': $out"

# $o is the output of the last command under test: notify_case sets it, and so do the role owner and
# context sections, which call orca-lc directly. Each section's asserts read the $o it just set.
o=""

# notify_case <want-rc> <want-log> <notify args...>: clear the log, notify from the main checkout, check rc and log.
# Sets $o to the notify output for further asserts.
notify_case() {
  local want_rc=$1 want_log=$2 rc; shift 2
  : >"$H/log"
  o=$(cd "$main" && "$lc" notify "$@" 2>&1); rc=$?
  assert_status "$rc" "$want_rc" "notify $* exit $rc: $o"
  assert_eq "$(cat "$H/log")" "$want_log" "notify $* prompted: $(cat "$H/log")"
}

echo "-- notify by ticket and role"
notify_case 0 "prompt abc1-propose" ABC-1 --role propose "x"
assert_eq "$o" "sent to sidsub abc1-propose $w1/docs" "notify by role did not report the subdirectory cwd: $o"

echo "-- notify by session-id prefix"
notify_case 0 "prompt abc1-propose" sidsub "x"
assert_eq "$o" "sent to sidsub abc1-propose $w1/docs" "notify by session id did not report the subdirectory cwd: $o"

echo "-- notify by name"
notify_case 0 "prompt abc1-propose" abc1-propose "x"

echo "-- notify by pane id"
notify_case 0 "prompt abc1-propose" p2 "x"

echo "-- notify by ticket, several sessions"
notify_case 2 "" ABC-1 "x"
assert_contains "$o" "abc1-orchestrator"
assert_contains "$o" "abc1-propose"
assert_not_contains "$o" "abc10-apply"

echo "-- role owner names the owner session in a worktree subdirectory"
o=$(cd "$main" && "$lc" role owner ABC-1 --set propose 2>&1); rc=$?
assert_status "$rc" 0 "role owner --set exit $rc: $o"
assert_eq "$o" "propose abc1-propose" "role owner did not resolve the subdirectory session: $o"

echo "-- context lists subdirectory sessions with their worktree dir"
o=$(cd "$main" && "$lc" context 2>&1)
assert_contains "$o" "peers (this repo, all worktrees; first column is the notify target):" "context printed no peers section: $o"
assert_contains "$o" "  sidsub  abc1-propose  idle  ABC-1  " "context did not list abc1-propose with dir ABC-1: $o"
assert_contains "$o" "  sidnest  abc2-review  idle  ABC-2  " "context did not list abc2-review with dir ABC-2: $o"

echo "-- notify by ticket, several sessions, owner recorded"
notify_case 0 "prompt abc1-propose" ABC-1 "x"
assert_eq "$o" "sent to sidsub abc1-propose $w1/docs" "notify did not reach the recorded owner: $o"

echo "-- notify a blocked peer in a worktree subdirectory"
notify_case 1 "" ABC-10 --role propose "x"
assert_eq "$o" "orca-lc: peer is blocked at a prompt, not sending: abc10-propose ABC-10" "blocked peer not named with its worktree dir: $o"
