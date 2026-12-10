# Shared helpers for tests/*.test.sh. Sourced by tests/run.sh; needs only bash, git and jq.
ORCA_SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export PATH="$ORCA_SRC/bin:$PATH" HERDR_ENV=0 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset ORCA_ROLE HERDR_PANE_ID HERDR_WORKSPACE_ID HERDR_TAB_ID CLAUDE_SESSION_ID
# Every mktemp lands under the empty dir run.sh hands in and removes after the file; HOME sits there
# too, so nothing reads or writes ~. CLAUDE_CONFIG_DIR would outrank HOME for Claude Code's config.
TMPDIR=${ORCA_TEST_TMP:?lib.sh is sourced by tests/run.sh, which sets ORCA_TEST_TMP}
export TMPDIR HOME="$TMPDIR/home"; mkdir "$HOME"; unset CLAUDE_CONFIG_DIR
# codegraph and codebase-memory-mcp are stubbed: worktree up would index each temp repo into the real store.
mkdir "$TMPDIR/bin"; for t in codegraph codebase-memory-mcp; do printf '#!/bin/sh\nexit 0\n' > "$TMPDIR/bin/$t"; chmod +x "$TMPDIR/bin/$t"; done
export PATH="$TMPDIR/bin:$PATH"

fails=0
fail() { echo "  FAIL: $*"; fails=$((fails+1)); }
assert_eq() { [ "$1" = "$2" ] || fail "${3:-expected '$2', got '$1'}"; }
assert_contains() { grep -qF -- "$2" <<<"$1" || fail "${3:-'$2' not in: $1}"; }
assert_not_contains() { if grep -qF -- "$2" <<<"$1"; then fail "${3:-'$2' unexpectedly in: $1}"; fi; }
assert_status() { [ "$1" = "$2" ] || fail "${3:-exit $1, expected $2}"; }

# native <path> -> the path as git prints it: Git Bash's mktemp gives /tmp/..., git gives C:/....
# Identity where cygpath is absent.
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

# new_repo [config-json] -> path of a fresh repo on main with one commit, a bare origin and
# .orca/config.json. The repo sits alone in a temp dir, so worktrees orca-lc makes next to it
# (in its parent) stay inside that dir.
new_repo() {
  local d cfg='{"project":"proj","gate":"true"}'; d=$(mktemp -d); [ -n "${1:-}" ] && cfg="$1"
  git init -q --bare -b main "$d/remote.git"
  git init -q -b main "$d/repo"
  mkdir -p "$d/repo/.orca"; echo "$cfg" > "$d/repo/.orca/config.json"
  echo seed > "$d/repo/README"; git -C "$d/repo" add -A; git -C "$d/repo" commit -qm seed
  git -C "$d/repo" remote add origin "$d/remote.git"; git -C "$d/repo" push -q origin main
  echo "$d/repo"
}

# hook_json <tool> <cwd> <command> [session_id] -> a PreToolUse payload for a Bash call; session_id only when given non-empty
hook_json() { jq -n --arg t "$1" --arg c "$2" --arg x "$3" --arg s "${4-}" \
  '{tool_name:$t, cwd:$c, tool_input:{command:$x}} + (if $s == "" then {} else {session_id:$s} end)'; }

# payload <event> <cwd> [jq-object…] -> a documented hook input for the event (code.claude.com/docs/en/hooks):
# the common fields plus the event's own, with each extra argument (a jq object expression, which may read
# $ENV) merged over them in order, e.g. payload PreToolUse "$r" '{tool_name: "Edit", tool_input: {file_path: $ENV.F}}'
payload() {
  local ev=$1 cwd=$2 f='.' a; shift 2
  for a in "$@"; do f+=" | . + ($a)"; done
  jq -n --arg ev "$ev" --arg cwd "$cwd" '
    {session_id: "test-session", transcript_path: "/dev/null", cwd: $cwd, permission_mode: "default", hook_event_name: $ev}
    + ({SessionStart: {source: "startup", model: "claude-test"},
        Stop: {stop_hook_active: false, last_assistant_message: "done", background_tasks: [], session_crons: []},
        PreToolUse: {tool_name: "Bash", tool_input: {command: "true"}, tool_use_id: "toolu_test"},
        PostToolUse: {tool_name: "Read", tool_input: {file_path: "/dev/null"}, tool_use_id: "toolu_test",
                      tool_response: {type: "text"}}}[$ev] // {})
    | '"$f"
}

# Parallel case runner. run_case <label> <cmd> [args…] starts <cmd args…> as a background job in a subshell with
# fails=0; the job's output is buffered and printed later, whole, under <label>, in start order, and its failure
# count (its fails, or the status of an early exit, capped at 99) is added to fails. Up to ORCA_TEST_JOBS jobs run
# at once (run.sh exports it). cases_done waits for every job left and prints it; run.sh calls it after each file.
# Both always return 0: failures travel only through fails. A job is finished once its .done marker exists; the
# outer subshell writes it, carrying the status, after the inner one ends however it ends. Bash 3.2: no wait -n,
# so the throttle waits for the oldest running job.
_rc_dir="$TMPDIR/.cases" _rc_n=0 _rc_shown=0; _rc_pids=() _rc_labels=()
# _rc_flush: print every finished job from the oldest unprinted one up to the first one still running.
_rc_flush() { local s
  while [ "$_rc_shown" -lt "$_rc_n" ] && [ -e "$_rc_dir/$_rc_shown.done" ]; do
    printf '%s\n' "${_rc_labels[_rc_shown]}"; cat "$_rc_dir/$_rc_shown.out"
    s=$(cat "$_rc_dir/$_rc_shown.done"); case $s in ''|*[!0-9]*) s=1;; esac
    fails=$((fails + (s > 99 ? 99 : s))); _rc_shown=$((_rc_shown + 1))
  done; }
# _rc_wait <n>: block until job n ends. An outer subshell killed before its marker counts as one failure,
# so the runner never waits on it forever.
_rc_wait() { wait "${_rc_pids[$1]}" 2>/dev/null
  [ -e "$_rc_dir/$1.done" ] || { echo "  FAIL: case job ended without a status" >> "$_rc_dir/$1.out"; echo 1 > "$_rc_dir/$1.done"; }; }
# _rc_running: how many started jobs have no .done marker; _rc_oldest: the first of them.
_rc_running() { local i=$_rc_shown r=0
  while [ "$i" -lt "$_rc_n" ]; do [ -e "$_rc_dir/$i.done" ] || r=$((r + 1)); i=$((i + 1)); done; echo "$r"; }
_rc_oldest() { local i=$_rc_shown
  while [ "$i" -lt "$_rc_n" ]; do [ -e "$_rc_dir/$i.done" ] || { echo "$i"; return; }; i=$((i + 1)); done; }
run_case() { local label=$1 n; shift
  mkdir -p "$_rc_dir"; _rc_flush
  while [ "$(_rc_running)" -ge "${ORCA_TEST_JOBS:-1}" ]; do
    _rc_wait "$(_rc_oldest)"; _rc_flush
  done
  n=$_rc_n
  # trap - INT: a background job ignores SIGINT by default, so Ctrl-C would leave it running.
  ( trap - INT; ( fails=0; "$@"; exit $((fails > 99 ? 99 : fails)) ) > "$_rc_dir/$n.out" 2>&1
    echo $? > "$_rc_dir/$n.st"; mv "$_rc_dir/$n.st" "$_rc_dir/$n.done" ) &
  _rc_pids[n]=$!; _rc_labels[n]=$label; _rc_n=$((n + 1))
  return 0; }
cases_done() { local o
  while [ "$_rc_shown" -lt "$_rc_n" ]; do
    o=$(_rc_oldest); [ -z "$o" ] || _rc_wait "$o"; _rc_flush
  done
  return 0; }
