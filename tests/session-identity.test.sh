# Identity is keyed by the session id, not by the pane id, so it survives `herdr pane move` and a session
# landing on a reused pane id reads none of it (#70)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
r=$(new_repo); cd "$r" || exit 1
export ORCA_PS_STOP=$$ ORCA_ROLE=apply  # ORCA_PS_STOP: nested_agent walks no further than this shell
gd=$(git rev-parse --absolute-git-dir)

# A herdr stub: logs each call; `agent list` answers $H/agents, `pane get` answers $H/pane.
H="$TMPDIR/hstate"; stub="$TMPDIR/hstub"; mkdir -p "$H" "$stub"
cat > "$stub/herdr" <<'STUB'
#!/bin/sh
echo "$*" >> "$HSTATE/log"
case "$1 $2" in
  "agent list") cat "$HSTATE/agents";;
  "pane get") cat "$HSTATE/pane";;
  *) echo '{"result":{}}';;
esac
STUB
chmod +x "$stub/herdr"
export HSTATE="$H"
agents() { echo "{\"result\":{\"agents\":$1}}" > "$H/agents"; }
agents '[]'; echo '{"result":{"pane":{}}}' > "$H/pane"
in_herdr() { HERDR_ENV=1 PATH="$stub:$PATH" "$@"; }

# 1. moved pane keeps identity
CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-a orca-lc name --set >/dev/null
out=$(CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-b orca-lc name)
assert_eq "$(jq -r .id <<<"$out")" s-one "moved pane: identity read by session id"
assert_eq "$(jq -r .name <<<"$out")" proj-apply "moved pane: same name"

# 2. no one else sends under it
assert_eq "$(CLAUDE_SESSION_ID=s-two HERDR_PANE_ID=pane-a orca-lc name | jq -r .id)" "" "reused pane id: no identity for another session"
f=$(CLAUDE_SESSION_ID=s-two HERDR_PANE_ID=pane-a orca-lc inbox send ABC-1 hello)
from=$(grep '^from: ' "$r/.orca/inbox/abc-1/$f")
assert_contains "$from" "from: pane:pane-a" "reused pane id: header names the pane"
assert_not_contains "$from" "s-one" "reused pane id: header does not carry the first session's id"

# 3. no session id, no identity
ids() { ls "$gd" | grep -E '^orca-(id|session)-' || true; }
before=$(ids); HERDR_PANE_ID=pane-z orca-lc name --set >/dev/null
assert_eq "$(ids)" "$before" "no session id: no identity file written"
assert_eq "$(HERDR_PANE_ID=pane-z orca-lc name | jq -r .id)" "" "no session id: name prints the default"

# 4. Claude Code's id
assert_eq "$(CLAUDE_CODE_SESSION_ID=s-one HERDR_PANE_ID=pane-q orca-lc name | jq -r .id)" s-one "CLAUDE_CODE_SESSION_ID: identity read"

# 5. herdr fallback
echo '{"result":{"pane":{"pane_id":"pane-h","agent_session":{"value":"s-herdr"}}}}' > "$H/pane"
HERDR_PANE_ID=pane-h in_herdr orca-lc name --set >/dev/null
[ -f "$gd/orca-id-s-herdr.json" ] || fail "herdr fallback: identity not keyed by the pane's agent_session"
assert_eq "$(jq -r .id "$gd/orca-id-s-herdr.json" 2>/dev/null)" s-herdr "herdr fallback: id field"
echo '{"result":{"pane":{}}}' > "$H/pane"

# 6. rename goes to the current pane
agents '[{"pane_id":"pane-new","agent_session":{"value":"s-one"},"agent_name":"x","cwd":"/nowhere"}]'
: > "$H/log"
CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-old in_herdr orca-lc name --set >/dev/null
assert_contains "$(cat "$H/log")" "agent rename pane-new proj-apply" "rename: the session's current pane"
assert_not_contains "$(cat "$H/log")" "agent rename pane-old" "rename: never the stale pane id"
agents '[]'; : > "$H/log"
CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-old in_herdr orca-lc name --set >/dev/null
assert_contains "$(cat "$H/log")" "agent rename pane-old proj-apply" "rename: falls back to the pane id when herdr lists no agent"

# 7. duplicate-name check skips this session's own agent
agents '[{"pane_id":"pane-other","agent_session":{"value":"s-one"},"agent_name":"proj-apply","cwd":"/nowhere"}]'
assert_eq "$(CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-old in_herdr orca-lc name --set | jq -r .name)" proj-apply "duplicate check: own agent is not a duplicate"
agents '[{"pane_id":"pane-other","agent_session":{"value":"s-else"},"agent_name":"proj-apply","cwd":"/nowhere"}]'
assert_eq "$(CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-old in_herdr orca-lc name --set | jq -r .name)" proj-apply2 "duplicate check: another session's agent still is"

# 8. tidy
touch "$gd/orca-session-pane-x.json" "$gd/orca-id-s-keep.json"
orca-lc tidy >/dev/null 2>&1
[ ! -e "$gd/orca-session-pane-x.json" ] || fail "tidy: old pane-keyed file left"
[ -e "$gd/orca-id-s-keep.json" ] || fail "tidy: session-keyed file removed"

# 9. peers marks this session's row by session id; a row without a sid, by the session's current pane
wd=$(git worktree list --porcelain | awk '/^worktree /{print $2; exit}')
row() { jq -n --arg p "$1" --arg s "$2" --arg n "$3" --arg c "$wd" '{pane_id:$p, agent_name:$n, agent_status:"idle", cwd:$c} + (if $s == "" then {} else {agent_session:{value:$s}} end)'; }
agents "[$(row pane-new s-one one),$(row pane-old s-else else),$(row pane-x "" bare)]"
out=$(CLAUDE_SESSION_ID=s-one HERDR_PANE_ID=pane-old in_herdr orca-lc peers)
assert_contains "$out" "* s-one  one" "peers: this session's row is marked by session id"
assert_not_contains "$out" "* s-else" "peers: the row on the stale pane id is not marked"
assert_eq "$(grep -c '^\*' <<<"$out")" 1 "peers: one row marked"
out=$(CLAUDE_SESSION_ID=s-none HERDR_PANE_ID=pane-x in_herdr orca-lc peers)
assert_contains "$out" "* pane:pane-x  bare" "peers: a row without a sid is marked by the current pane"
assert_eq "$(grep -c '^\*' <<<"$out")" 1 "peers: one row marked, by pane"

# 10. after a pane move and /clear, herdr still lists this agent under the old session id: the current pane comes
# from `pane get` on the stale pane id, so the agent's own row is not a duplicate
agents '[{"pane_id":"pane-new","agent_session":{"value":"s-before-clear"},"agent_name":"proj-apply","cwd":"/nowhere"}]'
echo '{"result":{"pane":{"pane_id":"pane-new"}}}' > "$H/pane"; : > "$H/log"
assert_eq "$(CLAUDE_SESSION_ID=s-cleared HERDR_PANE_ID=pane-old in_herdr orca-lc name --set | jq -r .name)" proj-apply "moved and cleared: own row is not a duplicate"
assert_contains "$(cat "$H/log")" "agent rename pane-new proj-apply" "moved and cleared: renames the pane herdr resolves"
echo '{"result":{"pane":{}}}' > "$H/pane"

# 11. peers in the case 10 state: herdr lists this session's row under its old session id, on the pane `pane get`
# resolves for the stale pane id; the same own-row rule as name --set marks that row, and no other
agents "[$(row pane-new s-before-clear proj-apply),$(row pane-old s-else else)]"
echo '{"result":{"pane":{"pane_id":"pane-new"}}}' > "$H/pane"
out=$(CLAUDE_SESSION_ID=s-cleared HERDR_PANE_ID=pane-old in_herdr orca-lc peers)
assert_contains "$out" "* s-before  proj-apply" "peers, moved and cleared: the own row is marked"
assert_eq "$(grep -c '^\*' <<<"$out")" 1 "peers, moved and cleared: one row marked"
echo '{"result":{"pane":{}}}' > "$H/pane"
