# The Claude review workflow keeps tokens away from the agent that reads PR text: the job running the
# agent has no GitHub write permission and gives it no shell, and the job that can write runs no agent.
# It also pins who can start a review, and its limits.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }

wf=$(cat "$ORCA_SRC/.github/workflows/claude-review.yml")
review=$(awk '/^  review:$/{on=1} /^  post:$/{on=0} on' <<<"$wf")
post=$(awk '/^  post:$/{on=1} on' <<<"$wf")

# 1. the agent runs in the review job only, and that job writes nothing on GitHub
assert_contains "$review" "anthropics/claude-code-action@"
assert_not_contains "$post" "uses:" "the post job holds a write token: it runs no action"
assert_eq "$(grep -E '^ *[a-z-]+: write' <<<"$review" | tr -d ' ')" "id-token:write" "the review job has a GitHub write permission"
assert_not_contains "$wf" "write-all"

# 2. no shell, no write tools, nothing outside the checkout, no .git
assert_eq "$(grep -E '^ *--permission-mode' <<<"$review" | xargs)" "--permission-mode dontAsk"
assert_eq "$(grep -E '^ *--tools' <<<"$review" | xargs)" "--tools Read,Grep,Glob,Agent" "the agent has a tool the review does not need"
assert_eq "$(grep -E '^ *--allowedTools' <<<"$review" | xargs)" "--allowedTools Agent,Task" "the agent is allowed more than its subagents"
# the quotes around the list become commas, so that ",$t," matches its first and last tools too
denied=$(grep -E '^ *--disallowedTools' <<<"$review")
for t in Bash Edit Write NotebookEdit WebFetch WebSearch 'Read(./.git/**)'; do
  assert_contains "${denied//\"/,}" ",$t," "$t is not denied to the reviewing agent"
done

# 3. neither checkout leaves its token behind
assert_eq "$(grep -c 'uses: actions/checkout@' <<<"$review")" "$(grep -c 'persist-credentials: false' <<<"$review")" "a checkout persists its token"

# the action stops at the first answer, so a pass in the background would be lost
assert_contains "$review" 'CLAUDE_CODE_DISABLE_BACKGROUND_TASKS: "1"'

# 4. who starts a review, and the limits. The condition is compared whole, so any change to it fails here
cond=$(awk '/^    if: >$/{on=1; next} /^    [^ ]/{on=0} on' <<<"$review" | tr -s ' \n' ' ')
want=$(tr -s ' \n' ' ' <<'EOF'
 contains(fromJSON('["Excalimbito","LFPaiser"]'),
   github.event.pull_request.user.login || github.event.comment.user.login) &&
 ((github.event_name == 'pull_request' &&
   !github.event.pull_request.draft &&
   github.event.pull_request.head.repo.full_name == github.repository) ||
  (github.event_name == 'issue_comment' &&
   github.event.issue.pull_request &&
   (startsWith(format('{0} ', github.event.comment.body), '@claude review ') ||
    startsWith(github.event.comment.body, fromJSON('"@claude review\r"')) ||
    startsWith(github.event.comment.body, fromJSON('"@claude review\n"')))))
EOF
)
assert_eq "$cond" "$want" "the condition that starts a review changed: $cond"
assert_eq "$(grep -E '^    timeout-minutes:' <<<"$review" | xargs)" "timeout-minutes: 25" "the review job's timeout changed"
assert_eq "$(grep -E '^ *--max-turns' <<<"$review" | xargs)" "--max-turns 40" "the agent's turn limit changed"
assert_eq "$(grep -A2 -E '^    concurrency:$' <<<"$review" | tail -n 2 | xargs)" \
  'group: claude-review-${{ github.event.pull_request.number || github.event.issue.number }} cancel-in-progress: true' \
  "the review job's concurrency changed"

# The steps below run as GitHub runs them (bash -e), with a stub gh.
temp_dir d
# step <name>: that step of the job on stdin, up to the next step
step() { awk -v first="      - name: $1" '/^      - /{on = ($0 == first)} on'; }
script() { awk '/^        run: \|$/{on=1; next} on' | sed 's/^          //'; }

# 5. a fork's code is never checked out: the first step refuses the PR unless GitHub says it is not from a fork
assert_eq "$(grep -m1 -E '^      - ' <<<"$review" | xargs)" "- name: Refuse a PR from a fork" "the fork check is not the first step"
step "Refuse a PR from a fork" <<<"$review" | script > "$d/fork.sh"
mkdir "$d/bin"
printf '#!/bin/sh\necho "$FORK"\n' > "$d/bin/gh"; chmod +x "$d/bin/gh"
for f in false true ''; do
  FORK=$f PR_NUMBER=1 PATH="$d/bin:$PATH" bash -e "$d/fork.sh" > /dev/null 2>&1; s=$?
  [ "$f" = false ] && want=0 || want=1
  assert_eq "$s" "$want" "fork check with isCrossRepository='$f': exit $s, expected $want"
done

# 6. the post step. This gh saves each payload, and fails once when $d/refuse exists
step "Post the review" <<<"$post" | script > "$d/post.sh"
cat > "$d/bin/gh" <<'EOF'
#!/bin/sh
n=$(($(cat "$D/calls") + 1)); echo "$n" > "$D/calls"; cat > "$D/payload$n"
[ ! -e "$D/refuse" ] || { rm "$D/refuse"; exit 1; }
EOF
run_post() { echo 0 > "$d/calls"
  (cd "$d" && D=$d PATH="$d/bin:$PATH" GH_REPO=o/r PR_NUMBER=1 HEAD_SHA=abc REVIEW=$1 bash -e post.sh) > "$d/out" 2>&1; }
one='{"summary":"S","comments":[{"path":"a.sh","line":3,"body":"B"}]}'

run_post "$one"; assert_eq "$?" 0 "posting a review failed"
assert_eq "$(cat "$d/calls")" 1
assert_eq "$(jq -c . "$d/payload1")" '{"commit_id":"abc","event":"COMMENT","body":"S","comments":[{"path":"a.sh","line":3,"side":"RIGHT","body":"B"}]}'

: > "$d/refuse"; run_post "$one"; assert_eq "$?" 0 "the fallback failed"
assert_eq "$(cat "$d/calls")" 2 "a refused review is not posted again"
assert_eq "$(jq -r .body "$d/payload2")" $'S\n\n**`a.sh:3`** B' "the fallback loses a finding"
assert_eq "$(jq -c .comments "$d/payload2")" '[]'

run_post ""; assert_eq "$?" 1 "an empty review passes"
assert_eq "$(cat "$d/calls")" 0
