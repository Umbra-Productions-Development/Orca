#!/usr/bin/env bash
# Posts a GitHub pull request event to Discord: one forum thread per pull request, titled "#<number> <title>".
# Pings the reviewer when a review is requested and the author when one arrives.
# Env: DISCORD_BOT_TOKEN; DISCORD_PR_FORUM, the forum channel's id; DISCORD_USERS, a JSON object of GitHub login to
# Discord user id; GITHUB_EVENT_PATH, set by Actions. The log is public: print no id and no response body.
set -euo pipefail
shopt -s inherit_errexit  # a failed lookup inside $(...) must stop the script, not open a second thread

# A review on a fork's pull request gets no secrets.
if [ -z "${DISCORD_BOT_TOKEN:-}" ] || [ -z "${DISCORD_PR_FORUM:-}" ]; then echo "Discord is not configured; skipped"; exit 0; fi
users=${DISCORD_USERS:-}; users=${users:-"{}"}

# api <path> [<json>]: GET, or POST when a body is given. Only a GET is retried: a POST whose answer was lost may
# have worked, and sending it again would open a second thread or ping twice.
api() {
  local opts=(--retry 3)
  [ $# = 1 ] || opts=(-H 'Content-Type: application/json' --data-binary "$2")
  curl -sS --fail --max-time 20 -H @<(printf 'Authorization: Bot %s\n' "$DISCORD_BOT_TOKEN") \
    -A 'DiscordBot (https://github.com, 1.0)' "${opts[@]}" "https://discord.com/api/v10$1"
}

# The message for this event, or nothing when it is not worth a post. Only the ids in allowed_mentions can ping, so
# a mention typed into a title or a login does nothing.
message=$(jq -c --argjson users "$users" '
  def post($text; $login):
    ($users[$login // ""] // null) as $id
    | {content: ($text + (if $id then " <@\($id)>" elif $login then " `\($login)`" else "" end)),
       allowed_mentions: {parse: [], users: [$id // empty]}};
  .pull_request as $pr
  | if .review then
      # An inline reply also arrives as a review, with state commented and no body.
      if .review.user.login == $pr.user.login or (.review.state == "commented" and (.review.body // "") == "") then empty
      else post("**\({approved: "Approved", changes_requested: "Changes requested"}[.review.state] // "Reviewed")** by `\(.review.user.login)`: <\(.review.html_url)>\nAuthor:"; $pr.user.login) end
    elif .action == "review_requested" then
      "**Review requested** by `\(.sender.login)` from" as $text
      | if .requested_reviewer then post($text; .requested_reviewer.login)
        else post("\($text) team `\(.requested_team.name)`"; null) end
    elif .action == "closed" then
      post("**\(if $pr.merged then "Merged" else "Closed without merging" end)** by `\(.sender.login)`"; null)
    else post("**\(if .action == "reopened" then "Reopened" else "Opened" end)** by `\(.sender.login)`"; null) end
' "$GITHUB_EVENT_PATH")
[ -n "$message" ] || { echo "nothing to post"; exit 0; }

number=$(jq -r .pull_request.number "$GITHUB_EVENT_PATH")
action=$(jq -r .action "$GITHUB_EVENT_PATH")
guild=$(api "/channels/$DISCORD_PR_FORUM" | jq -r .guild_id)

# find_thread: the id of this pull request's thread, active or archived, or nothing
find_thread() {
  local pick='first(.threads[] | select(.parent_id == $f and (.name | startswith("#\($n) "))) | .id) // empty'
  local page id before=
  page=$(api "/guilds/$guild/threads/active")
  while :; do
    id=$(jq -r --arg f "$DISCORD_PR_FORUM" --arg n "$number" "$pick" <<<"$page")
    [ -z "$id" ] || { echo "$id"; return; }
    [ -z "$before" ] || [ "$(jq -r .has_more <<<"$page")" = true ] || return 0
    page=$(api "/channels/$DISCORD_PR_FORUM/threads/archived/public?limit=100${before:+&before=$before}")
    before=$(jq -r '.threads[-1].thread_metadata.archive_timestamp // "end" | @uri' <<<"$page")
  done
}

thread=$(find_thread)
# A pull request opened with a reviewer sends opened and review_requested at once: let opened create the thread.
# ponytail: a wait, not a lock; two events that both outlast it make two threads.
if [ -z "$thread" ] && [ "$action" != opened ]; then sleep "${DISCORD_THREAD_WAIT:-30}"; thread=$(find_thread); fi

if [ -z "$thread" ]; then
  # Discord caps a thread name at 100 characters.
  thread=$(api "/channels/$DISCORD_PR_FORUM/threads" "$(jq -c '.pull_request
    | {name: "#\(.number) \(.title)"[:90], auto_archive_duration: 10080,
       message: {content: .html_url, allowed_mentions: {parse: []}}}' "$GITHUB_EVENT_PATH")" | jq -r .id)
fi
api "/channels/$thread/messages" "$message" >/dev/null
echo "posted $action for #$number"
