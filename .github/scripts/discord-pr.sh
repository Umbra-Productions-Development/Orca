#!/usr/bin/env bash
# Posts a GitHub pull request event to Discord: one forum thread per pull request, titled "#<number> <title>".
# Pings the reviewer when a review is requested and the author when one arrives. A tag on the thread shows whose turn
# it is. The thread of a merged or closed pull request is archived; Discord reopens it on the next message, and archives
# it again after an hour without one. A draft gets no thread until it is ready or a review is requested.
# Two lines in a description, read when the pull request first posts, join pull requests:
#   Replaces #<n>       continues in the thread of <n>, which takes the new title
#   Follow-up to #<n>   a new thread; it and the thread of <n> link to each other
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

# find_thread <number>: the id of that pull request's thread, active or archived; "taken" when another pull request
# replaced it and has its thread; or nothing
find_thread() {
  local number=$1 pick='[.threads[] | select(.parent_id == $f)] as $t
    | first(($t[] | select(.name | startswith("#\($n) ")) | .id),
            ($t[] | select(.name | endswith("(replaces #\($n))")) | "taken")) // empty'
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
    elif .action == "closed" and .pull_request.merged_at then post("**Merged** \($by)")
    elif .action == "closed" then post("**Closed without merging** \($by)")
    elif .action == "ready_for_review" then post("**Ready for review** \($by)")
    elif .action == "reopened" then post("**Reopened** \($by)")
    else post("**Opened** \($by)") end
' "$GITHUB_EVENT_PATH")
[ -n "$message" ] || { echo "nothing to post"; exit 0; }

# bare: the id of a review with state commented and no body, or -
{ read -r number; read -r action; read -r draft; read -r bare; } < <(jq -r '
  .pull_request.number, .action, .pull_request.draft,
  (.review // {} | if .state == "commented" and (.body // "") == "" then .id else "-" end)' "$GITHUB_EVENT_PATH")

# GitHub sends an inline reply as a bare review. A real review can be bare too, but holds a comment that starts a thread.
if [ "$bare" != - ]; then
  replies=$(gh api "repos/$GITHUB_REPOSITORY/pulls/$number/reviews/$bare/comments" --jq 'all(.[]; .in_reply_to_id != null)')
  if [ "$replies" = true ]; then echo "inline reply; nothing to post"; exit 0; fi
fi

forum=$(api "/channels/$DISCORD_PR_FORUM")
guild=$(jq -r .guild_id <<<"$forum")

# The thread's state after this event. A tag the forum does not have is left out. Archive times are in minutes.
patch=$(jq -c --argjson forum "$forum" '.pull_request as $pr
  | (if $pr.merged_at then "Merged" elif $pr.state == "closed" then "Closed"
     elif .review.state == "approved" then "Approved" elif .review then "Changes requested"
     else "Needs review" end) as $tag
  | ($pr.state == "closed") as $closed
  | {archived: $closed, auto_archive_duration: (if $closed then 60 else 10080 end)}
    + ([$forum.available_tags[]? | select(.name == $tag) | .id] | if . == [] then {} else {applied_tags: .} end)
' "$GITHUB_EVENT_PATH")

# say <thread> <text>: posts text that pings nobody
say() { api "/channels/$1/messages" "$(jq -nc --arg t "$2" '{content: $t, allowed_mentions: {parse: []}}')" >/dev/null; }

thread=$(find_thread "$number")
if [ "$thread" = taken ]; then echo "#$number was replaced; nothing to post"; exit 0; fi

if [ -z "$thread" ]; then
  case $action in review_requested|submitted) ;; *)
    if [ "$draft" = true ]; then echo "draft; nothing to post"; exit 0; fi;;
  esac
  { read -r url; read -r replaces; read -r follows; } < <(jq -r '.pull_request
    | def ref($word): first((.body // "") | capture("(^|\n)[-*> ]*\($word) #(?<n>[0-9]+)"; "i") | .n) // "-";
      .html_url, ref("replaces"), ref("follow-up to")' "$GITHUB_EVENT_PATH")

  if [ "$replaces" != - ]; then thread=$(find_thread "$replaces"); fi
  if [ -n "$thread" ] && [ "$thread" != taken ]; then
    say "$thread" "**Replaced** by $url"
    patch=$(jq -c --argjson patch "$patch" --arg old "$replaces" '.pull_request
      | $patch + {name: ("#\(.number) \(.title)"[:75] + " (replaces #\($old))")}' "$GITHUB_EVENT_PATH")
  else
    # Discord caps a thread name at 100 characters.
    thread=$(api "/channels/$DISCORD_PR_FORUM/threads" "$(jq -c '.pull_request
      | {name: "#\(.number) \(.title)"[:90], auto_archive_duration: 10080,
         message: {content: .html_url, allowed_mentions: {parse: []}}}' "$GITHUB_EVENT_PATH")" | jq -r .id)
  fi

  if [ "$follows" != - ]; then
    earlier=$(find_thread "$follows")
    if [ -n "$earlier" ] && [ "$earlier" != taken ] && [ "$earlier" != "$thread" ]; then
      archived=$(api "/channels/$earlier" | jq -r .thread_metadata.archived)
      # Pings the requested reviewers, or everyone in DISCORD_USERS but the author when none is requested yet.
      api "/channels/$earlier/messages" "$(jq -c --argjson users "$users" --arg thread "$thread" '.pull_request
        | ($users | with_entries(.key |= ascii_downcase)) as $ids
        | [.requested_reviewers[]?.login // empty | ascii_downcase] as $asked
        | (if $asked == [] then ($ids | keys) - [.user.login | ascii_downcase] else $asked end
           | map($ids[.] // empty)) as $ping
        | {content: (["**Follow-up:** <#\($thread)>"] + ($ping | map("<@\(.)>")) | join(" ")),
           allowed_mentions: {parse: [], users: $ping}}' "$GITHUB_EVENT_PATH")" >/dev/null
      if [ "$archived" = true ]; then api "/channels/$earlier" '{"archived":true}' PATCH >/dev/null; fi
      say "$thread" "**Follows** <#$earlier>"
    fi
  fi
fi

api "/channels/$thread/messages" "$message" >/dev/null
api "/channels/$thread" "$patch" PATCH >/dev/null
echo "posted $action for #$number"
