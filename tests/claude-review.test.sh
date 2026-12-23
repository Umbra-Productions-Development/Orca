# The Claude review workflow keeps tokens away from the agent that reads PR text: the job running the
# agent has no GitHub write permission and gives it no shell, and the job that can write runs no agent.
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
assert_eq "$(grep -E '^ *--allowedTools' <<<"$review" | xargs)" "--allowedTools Agent,Task" "the agent is allowed more than its subagents"
denied=$(grep -E '^ *--disallowedTools' <<<"$review")
for t in Bash Edit Write NotebookEdit WebFetch WebSearch 'Read(./.git/**)'; do
  assert_contains "${denied//\"/,}" ",$t," "$t is not denied to the reviewing agent"
done

# 3. neither checkout leaves its token behind
assert_eq "$(grep -c 'uses: actions/checkout@' <<<"$review")" "$(grep -c 'persist-credentials: false' <<<"$review")" "a checkout persists its token"
