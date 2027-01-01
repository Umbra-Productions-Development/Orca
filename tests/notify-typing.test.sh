# orca-lc notify reads the target's input box: a draft there queues the message for a deliverer instead of
# pasting it into the draft; an empty box, a dim suggestion or an unrecognized screen sends at once.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
# to-ticket: takes the first ticket-like word in the recipient's cwd, then its name: a pattern only the names here
# match keeps a temp path such as /tmp/claude-1000/ from counting as the recipient's ticket
r=$(new_repo '{"project":"proj","gate":"true","ticketPattern":"ABC-[0-9]+"}'); cd "$r" || exit 1
export HERDR_STUB; temp_dir HERDR_STUB
export PATH="$ORCA_SRC/tests/stub:$PATH" HERDR_ENV=1 ORCA_NOTIFY_DELIVERER=off
fx="$ORCA_SRC/tests/fixtures/notify-typing"
q="$r/.orca/inbox/session/aaaabbbb"
agents() { jq -n --arg c "$(native "$r")" '{result:{agents:[{agent_name:"abc1-orchestrator",agent_status:"idle",cwd:$c,
  tab_id:"t1",pane_id:"w1:p2",agent_session:{value:"aaaabbbbccccdddd"}}]}}' > "$HERDR_STUB/agents.json"; }
agents
screen() { cp "$fx/$1.ansi" "$HERDR_STUB/screen"; }
prompts() { grep -c '^agent prompt' "$HERDR_STUB/calls" 2>/dev/null || true; }
deliver() { if command -v timeout >/dev/null; then timeout 30 orca-lc notify --deliver "$1"; else orca-lc notify --deliver "$1"; fi; }
queued() { ls "$q"/*.md 2>/dev/null; }
crlf() { awk '{ printf "%s\r\n", $0 }' "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }  # sed -i and \r in sed are GNU-only
# live <file>: a herdr capture's line ends, CRLF between lines and the last unterminated. The fixture is stored LF, as
# the gate keeps CRLF out of the index; this puts back the bytes the live pane gave.
live() { awk '{ printf "%s%s", (NR > 1 ? "\r\n" : ""), $0 }' "$1" > "$1.tmp" && mv "$1.tmp" "$1"; }

# 1. a draft in the box: nothing typed into the pane, one queue file holds the text
screen draft; : > "$HERDR_STUB/calls"
out=$(orca-lc notify abc1-orchestrator "report ready" 2>&1); assert_status $? 0
assert_contains "$out" "queued for aaaabbbb abc1-orchestrator: the user is typing; delivers when the input clears ("
assert_eq "$(prompts)" 0 "a draft got a prompt pasted over it"
assert_eq "$(queued | wc -l | tr -d ' ')" 1 "not one queue file"
f=$(queued); assert_contains "$(cat "$f")" "report ready"
assert_contains "$(cat "$f")" "to-pane: w1:p2"
cmp -s "$fx/draft.ansi" "$HERDR_STUB/screen" || fail "the screen fixture changed"

# 2. the input clears: the deliverer sends it once, as its own prompt, and archives it
screen empty; : > "$HERDR_STUB/calls"
deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 1 "the deliverer did not send exactly one prompt"
assert_contains "$(cat "$HERDR_STUB/calls")" "[orca from "
assert_contains "$(cat "$HERDR_STUB/calls")" "report ready"
[ ! -e "$f" ] || fail "the delivered file is still queued"
assert_eq "$(ls "$q/archive" 2>/dev/null | wc -l | tr -d ' ')" 1 "the delivered file is not in archive/"

# a multi-line draft in the live Claude Code shape (CRLF lines, the last unterminated, three draft lines), a
# one-line draft read with CRLF line ends, a draft under a titled top rule, and a shell-mode box (!), with a command
# or empty, where a pasted message would run as a command, queue too
for s in draft-multiline draft draft-titled shell-draft shell-empty; do
  screen "$s"; [ "$s" = draft ] && crlf "$HERDR_STUB/screen"; [ "$s" = draft-multiline ] && live "$HERDR_STUB/screen"
  : > "$HERDR_STUB/calls"; out=$(orca-lc notify abc1-orchestrator "again" 2>&1); assert_contains "$out" "queued for " "$s: $out"
  assert_eq "$(prompts)" 0 "$s: a draft got a prompt"
done
rm -f "$q"/*.md

# 3. a dim suggestion, a working session's grey prompt, an empty box read with CRLF: sent at once
for s in suggestion empty-working empty; do
  screen "$s"; [ "$s" = empty ] && crlf "$HERDR_STUB/screen"; : > "$HERDR_STUB/calls"
  out=$(orca-lc notify abc1-orchestrator "hello" 2>&1); assert_status $? 0
  assert_contains "$out" "sent to aaaabbbb abc1-orchestrator" "$s: $out"
  assert_not_contains "$out" "input box not recognized" "$s: $out"
  assert_eq "$(prompts)" 1 "$s: not one prompt"
done
assert_eq "$(queued)" "" "a send left a queue file"

# 4. no input box on the screen, or nothing read at all: sent, and says so
for s in no-box none; do
  if [ "$s" = none ]; then rm -f "$HERDR_STUB/screen"; else screen "$s"; fi; : > "$HERDR_STUB/calls"
  out=$(orca-lc notify abc1-orchestrator "hello" 2>&1); assert_status $? 0
  assert_contains "$out" "sent to aaaabbbb abc1-orchestrator" "$s: $out"
  assert_contains "$out" "(input box not recognized)" "$s: $out"
  assert_eq "$(prompts)" 1 "$s: not one prompt"
done

# 5. the recipient drains its session queue first: the deliverer finds it gone and sends nothing
screen draft; orca-lc notify abc1-orchestrator "drain me" >/dev/null 2>&1; f=$(queued)
(HERDR_ENV= HERDR_PANE_ID=w1:p2 CLAUDE_SESSION_ID=aaaabbbbccccdddd orca-lc name --set >/dev/null)
out=$(HERDR_PANE_ID=w1:p2 orca-lc inbox read 2>&1); assert_status $? 0
assert_contains "$out" "--- inbox: "; assert_contains "$out" "drain me"
assert_eq "$(queued)" "" "inbox read left the session queue"
screen empty; : > "$HERDR_STUB/calls"
deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent a drained message"

# 6. the target is gone: the deliverer exits and the message stays queued
screen draft; orca-lc notify abc1-orchestrator "keep me" >/dev/null 2>&1; f=$(queued)
echo '{"result":{"agents":[]}}' > "$HERDR_STUB/agents.json"; screen empty; : > "$HERDR_STUB/calls"
deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent to a gone target"
[ -f "$f" ] || fail "the message left the queue when the target went away"
rm -f "$q"/*.md; agents

# another session now in the target's pane (its sid does not start with the queue's sid8): the deliverer leaves the
# message queued for its own session and exits; a pane whose agent reports no sid yet is waited on
screen draft; orca-lc notify abc1-orchestrator "not yours" >/dev/null 2>&1; f=$(queued); screen empty
jq '.result.agents[0].agent_session.value = "eeeeffff00001111"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
: > "$HERDR_STUB/calls"; deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent to the pane's next session"
[ -f "$f" ] || fail "the message left the queue for another session"
if command -v timeout >/dev/null; then
  jq 'del(.result.agents[0].agent_session)' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
  : > "$HERDR_STUB/calls"; timeout 5 orca-lc notify --deliver "$f"; assert_status $? 124
  assert_eq "$(prompts)" 0 "the deliverer sent to a pane with no session id"; [ -f "$f" ] || fail "the wait took the message out"
fi
rm -f "$q"/*.md; agents

# the recipient ran /clear (a new sid in the same pane) and its name carries a ticket: the deliverer sends nothing to
# the new session and moves the message to that ticket's inbox, which the ticket's sessions drain
jq '.result.agents[0].agent_name = "abc-12-apply"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
screen draft; orca-lc notify abc-12-apply "after clear" >/dev/null 2>&1; f=$(queued); screen empty
assert_contains "$(cat "$f")" "to-ticket: abc-12"
jq '.result.agents[0].agent_session.value = "eeeeffff00001111"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
: > "$HERDR_STUB/calls"; deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent to the session that followed /clear"
[ ! -e "$f" ] || fail "the message stayed in the queue of a session that is gone"
assert_eq "$(ls .orca/inbox/abc-12/*.md 2>/dev/null | wc -l | tr -d ' ')" 1 "the message is not in the ticket inbox"
out=$(orca-lc inbox read abc-12 2>&1); assert_contains "$out" "after clear"
rm -f "$q"/*.md; agents

# the recipient exited (no agent reports its sid and none is in its pane, as role retire leaves it) and its name
# carries a ticket: the deliverer sends nothing and moves the message to that ticket's inbox
jq '.result.agents[0].agent_name = "abc-12-apply"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
screen draft; orca-lc notify abc-12-apply "after exit" >/dev/null 2>&1; f=$(queued); screen empty
echo '{"result":{"agents":[]}}' > "$HERDR_STUB/agents.json"
: > "$HERDR_STUB/calls"; deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent to a session that exited"
[ ! -e "$f" ] || fail "the message stayed in the queue of a session that exited"
out=$(orca-lc inbox read abc-12 2>&1); assert_contains "$out" "after exit"
rm -f "$q"/*.md; agents

# past notifyQueueTimeoutMin the deliverer gives up and leaves the message queued
screen draft; orca-lc notify abc1-orchestrator "too late" >/dev/null 2>&1; f=$(queued)
old="$q/1-$(basename "$f" | cut -d- -f2-)"; mv "$f" "$old"; : > "$HERDR_STUB/calls"
deliver "$old"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent past its timeout"
[ -f "$old" ] || fail "the message left the queue on timeout"

# a deliverer killed mid-send leaves <file>.sending: inbox read leaves a fresh one to its deliverer, drains a stale one
rm -f "$q"/*.md; screen draft; orca-lc notify abc1-orchestrator "stuck send" >/dev/null 2>&1; f=$(queued)
mv "$f" "$f.sending"; touch "$f.sending"
out=$(HERDR_PANE_ID=w1:p2 orca-lc inbox read 2>&1); assert_status $? 0
assert_not_contains "$out" "stuck send" "inbox read took a .sending a live deliverer may hold"
touch -t 202001010000 "$f.sending"
out=$(HERDR_PANE_ID=w1:p2 orca-lc inbox read 2>&1); assert_status $? 0
assert_contains "$out" "--- inbox: $(basename "$f")"; assert_contains "$out" "stuck send"
[ ! -e "$f.sending" ] || fail "the stale .sending is still in the queue"
[ -f "$q/archive/$(basename "$f")" ] || fail "the stale .sending is not archived under its .md name"

# with leakCheck on, a denylisted term in the text queues nothing, as inbox send refuses it
cp .orca/config.json "$TMPDIR/config.json"; jq '.leakCheck = true' "$TMPDIR/config.json" > .orca/config.json
echo zebra > .orca/denylist; screen draft; : > "$HERDR_STUB/calls"
out=$(orca-lc notify abc1-orchestrator "a zebra here" 2>&1); st=$?
assert_eq "$st" 1 "a denylisted queued text did not refuse with 1: $out"
assert_contains "$out" "refused, nothing written"; assert_not_contains "$out" "queued for"
assert_eq "$(queued)" "" "a denylisted text was queued"
assert_eq "$(prompts)" 0 "a denylisted text was sent"
cp "$TMPDIR/config.json" .orca/config.json; rm -f .orca/denylist

# a queue folder that cannot be written: notify fails with a message and does not say it queued anything
rm -f "$q"/*.md; mkdir -p "$q"; chmod 555 "$q"
if [ ! -w "$q" ]; then
  screen draft; out=$(orca-lc notify abc1-orchestrator "unwritable" 2>&1); st=$?
  [ "$st" != 0 ] || fail "an unwritable queue exited 0: $out"
  assert_contains "$out" "nothing queued"; assert_not_contains "$out" "queued for"
fi
chmod 755 "$q"
# a queue folder that cannot be created: the same message, naming the file it would have written
rm -rf "$q"; chmod 555 "$(dirname "$q")"
if [ ! -w "$(dirname "$q")" ]; then
  screen draft; out=$(orca-lc notify abc1-orchestrator "uncreatable" 2>&1); st=$?
  [ "$st" != 0 ] || fail "an uncreatable queue exited 0: $out"
  assert_contains "$out" "orca-lc: could not write "; assert_contains "$out" "inbox/session/aaaabbbb/"
  assert_contains "$out" ".md, nothing queued"
  assert_not_contains "$out" "queued for"
fi
chmod 755 "$(dirname "$q")"

# passing failures keep the deliverer going: a failed agent list once, then herdr refusing the prompt once (the message
# goes back to the queue), and the message still goes out on a later try, once
rm -f "$q"/*.md; screen draft; orca-lc notify abc1-orchestrator "refused once" >/dev/null 2>&1; f=$(queued); screen empty
: > "$HERDR_STUB/calls"; : > "$HERDR_STUB/list-fail-once"; : > "$HERDR_STUB/prompt-fail-once"
deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 2 "not one refused prompt and one sent"
[ ! -e "$f" ] && [ ! -e "$f.sending" ] || fail "the message stayed in the queue after the retry sent it"
assert_eq "$(ls "$q/archive" | grep -c "^$(basename "$f")$")" 1 "the retried message is not in archive/"

# a recipient whose cwd moved into a subdirectory is still found by its pane
screen draft; orca-lc notify abc1-orchestrator "moved" >/dev/null 2>&1; f=$(queued); screen empty
jq --arg c "$(native "$r")/sub" '.result.agents[0].cwd = $c' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
: > "$HERDR_STUB/calls"; deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 1 "the deliverer took a moved recipient for gone"; agents

# a recipient whose pane moved to another workspace (herdr gives it a new pane id): a queue keyed by session id
# finds the session by its id and sends to the pane it is in now
screen draft; orca-lc notify abc1-orchestrator "followed" >/dev/null 2>&1; f=$(queued); screen empty
jq '.result.agents[0].pane_id = "w2:p5"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
: > "$HERDR_STUB/calls"; deliver "$f"; assert_status $? 0
assert_eq "$(prompts)" 1 "the deliverer took a moved pane for a gone recipient"
assert_eq "$(grep -c '^agent prompt w2:p5 .*followed' "$HERDR_STUB/calls")" 1 "the deliverer did not send to the session's new pane"
grep -q '^pane read w2:p5' "$HERDR_STUB/calls" || fail "the deliverer did not read the session's new pane"; agents

# herdr refuses every prompt: the message is back in the queue after each try, and the deliverer keeps trying
rm -f "$q"/*.md; screen draft; orca-lc notify abc1-orchestrator "refused always" >/dev/null 2>&1; f=$(queued); screen empty
if command -v timeout >/dev/null; then
  : > "$HERDR_STUB/calls"; HERDR_STUB_PROMPT_FAIL=1 timeout 5 orca-lc notify --deliver "$f"; assert_status $? 124
  [ "$(prompts)" -ge 1 ] || fail "the deliverer never tried the prompt"
  [ -f "$f" ] || fail "a refused prompt took the message out of the queue"; [ ! -e "$f.sending" ] || fail "a refused prompt left .sending"
fi

# a target blocked at a prompt: the deliverer waits, sending nothing, though the input is clear
if command -v timeout >/dev/null; then
  jq '.result.agents[0].agent_status = "blocked"' "$HERDR_STUB/agents.json" > "$HERDR_STUB/a.json" && mv "$HERDR_STUB/a.json" "$HERDR_STUB/agents.json"
  : > "$HERDR_STUB/calls"; timeout 5 orca-lc notify --deliver "$f"; assert_status $? 124
  assert_eq "$(prompts)" 0 "the deliverer sent to a blocked target"; [ -f "$f" ] || fail "the wait took the message out of the queue"
  agents
fi

# context at the next session start shows a message whose deliverer gave up, and drains it
out=$(HERDR_PANE_ID=w1:p2 orca-lc context 2>&1)
assert_contains "$out" "--- inbox: $(basename "$f")"; assert_contains "$out" "refused always"
assert_eq "$(queued)" "" "context left the session queue"

# a drain that runs between the deliverer's claim and its send: the message reaches the session once, by the drain
# or by the prompt, and no prompt goes out empty. The queued file is old, as one whose deliverer waited past 5 minutes.
rm -f "$q"/*.md "$q"/*.sending; screen draft; orca-lc notify abc1-orchestrator "raced once" >/dev/null 2>&1; f=$(queued)
touch -t 202001010000 "$f"; screen empty; : > "$HERDR_STUB/calls"
sh="$TMPDIR/race"; mkdir -p "$sh"
cat > "$sh/touch" <<EOF
#!/usr/bin/env bash
# at the deliverer's first touch of a file in the queue, the recipient drains the queue, once
for a; do case "\$a" in "$q"/*) [ -e "$sh/done" ] || { : > "$sh/done"; HERDR_PANE_ID=w1:p2 orca-lc inbox read > "$sh/drained" 2>&1; };; esac; done
PATH="\${PATH#"$sh":}" exec touch "\$@"
EOF
chmod +x "$sh/touch"
(PATH="$sh:$PATH"; deliver "$f"); assert_status $? 0
[ -e "$sh/done" ] || fail "the deliverer never touched the queued file, the race did not run"
n=$(( $(grep -c 'raced once' "$sh/drained" 2>/dev/null || true) + $(grep -c '^agent prompt.*raced once' "$HERDR_STUB/calls" || true) ))
assert_eq "$n" 1 "the message reached the session $n times"
assert_eq "$(grep '^agent prompt' "$HERDR_STUB/calls" | grep -vc 'raced once')" 0 "the deliverer sent a prompt without the text"
assert_eq "$(ls "$q" | grep -c '\.sending$')" 0 "the race left a .sending in the queue"

# a queued file with no text: the deliverer sends nothing and takes it out of the queue
rm -f "$q"/*.md; e="$q/$(date +%s)-empty.md"; printf 'from: x\nat: y\nto-pane: w1:p2\n\n' > "$e"; : > "$HERDR_STUB/calls"
deliver "$e"; assert_status $? 0
assert_eq "$(prompts)" 0 "the deliverer sent an empty message"
[ ! -e "$e" ] && [ ! -e "$e.sending" ] || fail "the empty message is still in the queue"
