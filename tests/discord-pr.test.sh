# .github/scripts/discord-pr.sh: which pull request events post, whom they ping, and one thread per pull request.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }

temp_dir d
# curl: logs "<path> <body>" for a POST, after "PATCH " for a PATCH, and answers a GET from $d/active and $d/archived; the network is never
# reached. It fails, as curl does, on a path that matches $d/fail, and on a call without the token or --fail.
cat > "$TMPDIR/bin/curl" <<'STUB'
#!/usr/bin/env bash
body= retry= fail= auth= method=
while [ $# -gt 1 ]; do
  case $1 in
    --data-binary) body=$2;; --retry) retry=1;; --fail) fail=1;; -X) [ "$2" = POST ] || method="$2 ";;
    -H) case $2 in @*) auth=$(cat "${2#@}");; esac;;
  esac; shift
done
path=${1#https://discord.com/api/v10}
[ -n "$fail" ] && [ "$auth" = 'Authorization: Bot sekret' ] || { echo "BAD CALL $path" >> "$D/posts"; exit 2; }
[ ! -e "$D/fail" ] || case $path in *"$(cat "$D/fail")"*) exit 22;; esac
if [ -n "$body" ]; then
  [ -z "$retry" ] || echo RETRIED >> "$D/posts"
  printf '%s%s %s\n' "$method" "$path" "$body" >> "$D/posts"; echo '{"id":"new"}'; exit
fi
case $path in
  */threads/active) cat "$D/active";;
  */archived/public*before=*) cat "$D/archived2";;
  */archived/public*) cat "$D/archived";;
  *) echo '{"guild_id":"g"}';;
esac
STUB
# gh: answers the comments of review 9 from $d/comments, through the caller's --jq
cat > "$TMPDIR/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2 $3" = 'api repos/o/r/pulls/7/reviews/9/comments --jq' ] && jq -r "$4" "$D/comments"
STUB
chmod +x "$TMPDIR/bin/curl" "$TMPDIR/bin/gh"
export D=$d DISCORD_BOT_TOKEN=sekret DISCORD_PR_FORUM=forum DISCORD_USERS='{"Ann":"111","bob":"222"}' GITHUB_REPOSITORY=o/r
export GITHUB_EVENT_PATH=$d/event
none='{"threads":[],"has_more":false}'
thread() { printf '{"threads":[{"id":"%s","parent_id":"%s","name":"%s","thread_metadata":{"archive_timestamp":"2026-01-01T00:00:00+00:00"}}],"has_more":%s}' "$@"; }

# run <jq filter over the base event>: runs the script on it; sets out, st and posts
run() {
  jq -n '{action:"opened", sender:{login:"ann"}, pull_request:{number:7, title:"Fix @everyone", html_url:"https://x/7", state:"open",
    merged:false, user:{login:"ann"}}}' | jq "$1" > "$d/event"
  : > "$d/posts"; out=$(bash "$ORCA_SRC/.github/scripts/discord-pr.sh" 2>&1); st=$?; posts=$(cat "$d/posts")
  assert_status "$st" 0 "script failed on $1: $out"
}
review() { echo ".action=\"submitted\" | .review={id:9, state:\"$1\", body:\"$2\", user:{login:\"$3\"}, html_url:\"https://x/r\"}"; }
reset() { echo "$none" > "$d/active"; echo "$none" > "$d/archived"; echo "$none" > "$d/archived2"; }

# opened: a new thread, then the event in it, with no ping
reset; run .
assert_contains "$posts" '/channels/forum/threads {"name":"#7 Fix @everyone"'
assert_contains "$posts" '/channels/new/messages {"content":"**Opened** by `ann`","allowed_mentions":{"parse":[],"users":[]}}'
assert_not_contains "$out" sekret "the token reached the log"
assert_not_contains "$posts" RETRIED "a POST may be sent twice"
run '.action="reopened"'; assert_contains "$posts" '**Reopened** by `ann`'
run '.pull_request.title=("x" * 200)'; assert_eq "$(head -1 "$d/posts" | cut -d' ' -f2- | jq '.name | length')" 90

# a review request reuses the thread and pings the reviewer; #70 and another channel's #7 are not this thread
thread t7 forum '#7 Old title' false > "$d/active"
run '.action="review_requested" | .requested_reviewer={login:"bob"}'
assert_eq "$posts" '/channels/t7/messages {"content":"**Review requested** by `ann` from <@222>","allowed_mentions":{"parse":[],"users":["222"]}}'
thread t70 forum '#70 Other' false > "$d/active"; run .; assert_contains "$posts" /channels/new/messages
thread t7 elsewhere '#7 Other' false > "$d/active"; run .; assert_contains "$posts" /channels/new/messages

# an archived thread is found, on a later page too
reset; thread old forum '#7 x' false > "$d/archived"; run .; assert_contains "$posts" /channels/old/messages
thread t6 forum '#6 x' true > "$d/archived"; thread older forum '#7 x' false > "$d/archived2"
run .; assert_contains "$posts" /channels/older/messages

# reviews ping the author; an inline reply and the author's own review post nothing
run "$(review changes_requested '' bob)"
assert_contains "$posts" '**Changes requested** by `bob`'; assert_contains "$posts" '"users":["111"]'
run "$(review approved '' bob)"; assert_contains "$posts" '**Approved** by `bob`'
run "$(review commented 'see notes' bob)"; assert_contains "$posts" '**Reviewed** by `bob`'
echo '[{"in_reply_to_id":5}]' > "$d/comments"; run "$(review commented '' bob)"; assert_eq "$posts" ''
# a review of inline comments alone, with no summary, is a review
echo '[{"in_reply_to_id":5},{"id":6}]' > "$d/comments"; run "$(review commented '' bob)"
assert_contains "$posts" '**Reviewed** by `bob`'; assert_contains "$posts" '"users":["111"]'
run "$(review commented 'note' ann)"; assert_eq "$posts" ''

# merged and closed differ; a reviewer with no Discord id is named, not pinged
archive='PATCH /channels/older {"archived":true}'
run '.action="closed" | .pull_request.state="closed" | .pull_request.merged=true'; assert_contains "$posts" '**Merged** by `ann`'
assert_eq "$(tail -1 "$d/posts")" "$archive" "a merged pull request's thread is archived, after its post"
run "$(review approved '' bob) | .pull_request.state=\"closed\""
assert_eq "$(tail -1 "$d/posts")" "$archive" "a review after the merge leaves the thread archived"
run '.action="reopened"'; assert_not_contains "$posts" archived\":true
run '.action="closed" | .pull_request.state="closed"'; assert_eq "$(tail -1 "$d/posts")" "$archive"; assert_contains "$posts" '**Closed without merging** by `ann`'
run '.action="review_requested" | .requested_reviewer={login:"eve"}'
assert_contains "$posts" 'from `eve`","allowed_mentions":{"parse":[],"users":[]}'
# a team is named, and never pings a person of the same name
run '.action="review_requested" | .requested_team={name:"bob"}'
assert_contains "$posts" 'from team `bob`","allowed_mentions":{"parse":[],"users":[]}'

# no token (a review on a fork): skipped, not failed
DISCORD_BOT_TOKEN='' run .; assert_eq "$posts" ''; assert_contains "$out" skipped
DISCORD_PR_FORUM='' run .; assert_eq "$posts" ''; assert_contains "$out" skipped

# a failed lookup, of active or archived threads, stops the script: it must not loop, or open a second thread
reset
for path in threads/active archived/public; do
  echo "$path" > "$d/fail"; : > "$d/posts"
  bash "$ORCA_SRC/.github/scripts/discord-pr.sh" >/dev/null 2>&1; st=$?
  assert_eq "$st" 22 "a failed $path lookup exited $st, expected curl's 22"; assert_eq "$(cat "$d/posts")" ''
done
