#!/usr/bin/env bash
# Posts a GitHub pull request event to Discord: one forum thread per pull request, titled "#<number> <title>".
# Pings the reviewer when a review is requested and the author when one arrives. Archives the thread of a merged or
# closed pull request; Discord reopens it on the next message, such as the one for a reopened pull request.
# Env: DISCORD_BOT_TOKEN; DISCORD_PR_FORUM, the forum channel's id; DISCORD_USERS, a JSON object of GitHub login to
# Discord user id; GH_TOKEN; GITHUB_EVENT_PATH and GITHUB_REPOSITORY, set by Actions. The log is public: print no id
# and no response body. The workflow runs one of these at a time per pull request, so nothing here guards a race.
# Bash 3.2 has no inherit_errexit: inside $(...) set -e is off, so every step in find_thread ends in || return.
set -euo pipefail

# A fork's pull request gets no secrets.
if [ -z "${DISCORD_BOT_TOKEN:-}" ] || [ -z "${DISCORD_PR_FORUM:-}" ]; then echo "Discord is not configured; skipped"; exit 0; fi
users=${DISCORD_USERS:-}; users=${users:-"{}"}

# api <path> [<json> [<method>]]: GET, or POST (or <method>) when a body is given. Only a GET is retried: a POST whose
# answer was lost may have worked, and sending it again would open a second thread or ping twice.
api() {
  local opts=(--retry 3)
  [ $# = 1 ] || opts=(-X "${3:-POST}" -H 'Content-Type: application/json' --data-binary "$2")
  curl -sS --fail --max-time 20 -H @<(printf 'Authorization: Bot %s\n' "$DISCORD_BOT_TOKEN") \
    -A 'DiscordBot (https://github.com, 1.0)' "${opts[@]}" "https://discord.com/api/v10$1"
}

# find_thread: the id of this pull request's thread, active or archived, or nothing
find_thread() {
  local pick='first(.threads[] | select(.parent_id == $f and (.name | startswith("#\($n) "))) | .id) // empty'
  local page id before='' i
  page=$(api "/guilds/$guild/threads/active") || return
  id=$(jq -r --arg f "$DISCORD_PR_FORUM" --arg n "$number" "$pick" <<<"$page") || return
  # ponytail: at most 1000 archived threads, newest first; raise the count if the forum outgrows it
  for ((i = 0; i < 10; i++)); do
    [ -z "$id" ] || break
    page=$(api "/channels/$DISCORD_PR_FORUM/threads/archived/public?limit=100${before:+&before=$before}") || return
    id=$(jq -r --arg f "$DISCORD_PR_FORUM" --arg n "$number" "$pick" <<<"$page") || return
    [ "$(jq -r .has_more <<<"$page")" = true ] || break
    before=$(jq -r '.threads[-1].thread_metadata.archive_timestamp | @uri' <<<"$page") || return
  done
  echo "$id"
}

# The message for this event, or nothing for an author's review of their own pull request. Only the id in
# allowed_mentions can ping, so a mention typed into a title or a login does nothing. GitHub logins ignore case.
message=$(jq -c --argjson users "$users" '
  ($users | with_entries(.key |= ascii_downcase)) as $ids
  | {approved: "Approved", changes_requested: "Changes requested", commented: "Reviewed"} as $verdicts
  | def post($text): {content: $text, allowed_mentions: {parse: [], users: []}};
    def post($text; $login):
      $ids[$login | ascii_downcase] as $id
      | if $id then post("\($text) <@\($id)>") | .allowed_mentions.users = [$id] else post("\($text) `\($login)`") end;
    def review_post($author):
      "**\($verdicts[.state] // "Reviewed")** by `\(.user.login)`: <\(.html_url)>" as $text
      | if .user.login == $author then empty else post("\($text)\nAuthor:"; $author) end;
  "by `\(.sender.login)`" as $by
  | if .review then .pull_request.user.login as $author | .review | review_post($author)
    elif .action == "review_requested" then
      if .requested_reviewer then post("**Review requested** \($by) from"; .requested_reviewer.login)
      else post("**Review requested** \($by) from team `\(.requested_team.name)`") end
    elif .action == "closed" and .pull_request.merged then post("**Merged** \($by)")
    elif .action == "closed" then post("**Closed without merging** \($by)")
    elif .action == "reopened" then post("**Reopened** \($by)")
    else post("**Opened** \($by)") end
' "$GITHUB_EVENT_PATH")
[ -n "$message" ] || { echo "nothing to post"; exit 0; }

# bare: the id of a review with state commented and no body, or -
{ read -r number; read -r action; read -r state; read -r bare; } < <(jq -r '
  .pull_request.number, .action, .pull_request.state,
  (.review // {} | if .state == "commented" and (.body // "") == "" then .id else "-" end)' "$GITHUB_EVENT_PATH")

# GitHub sends an inline reply as a bare review. A real review can be bare too, but holds a comment that starts a thread.
if [ "$bare" != - ]; then
  replies=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$number/reviews/$bare/comments" --jq 'all(.[]; .in_reply_to_id != null)')
  if [ "$replies" = true ]; then echo "inline reply; nothing to post"; exit 0; fi
fi

guild=$(api "/channels/$DISCORD_PR_FORUM" | jq -r .guild_id)
thread=$(find_thread)
if [ -z "$thread" ]; then
  # Discord caps a thread name at 100 characters.
  thread=$(api "/channels/$DISCORD_PR_FORUM/threads" "$(jq -c '.pull_request
    | {name: "#\(.number) \(.title)"[:90], auto_archive_duration: 10080,
       message: {content: .html_url, allowed_mentions: {parse: []}}}' "$GITHUB_EVENT_PATH")" | jq -r .id)
fi
api "/channels/$thread/messages" "$message" >/dev/null
# After every post, not only the closing one: a review that arrives after the merge has just reopened the thread.
if [ "$state" = closed ]; then api "/channels/$thread" '{"archived":true}' PATCH >/dev/null; fi
echo "posted $action for #$number"
