# Shared helpers for tests/*.test.sh. Sourced by tests/run.sh; needs only bash, git and jq.
# Clear the calling session's ORCA_* and HERDR_* variables (ORCA_TICKET, ORCA_ROLE, HERDR_SOCKET_PATH...),
# so the suite gives the same result from any tab (#302). ORCA_TEST_* is the suite's own namespace and stays: what
# run.sh sets (ORCA_TEST_TMP, and ORCA_TEST_REAL_HOME, ORCA_TEST_ROOT and ORCA_TEST_TOKEN, which safe_rm checks
# against) and the stub settings sandbox() in install-lib.sh sets and resets (ORCA_TEST_UNAME, ORCA_TEST_PLUGINS...).
for v in $(compgen -e); do
  case $v in ORCA_TEST_*) ;; ORCA_*|HERDR_*) unset "$v" ;; esac
done; unset v
ORCA_SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
export PATH="$ORCA_SRC/bin:$PATH" HERDR_ENV=0 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
unset CLAUDE_SESSION_ID CLAUDE_CODE_SESSION_ID ORCA_TICKET
# Every mktemp lands under the dir run.sh hands in, which holds only the run's marker and goes through safe_rm
# after the file. HOME sits there too, as SANDBOX_HOME (the test-owned name for it), so nothing reads or writes ~.
# CLAUDE_CONFIG_DIR would outrank HOME for Claude Code's config.
TMPDIR=${ORCA_TEST_TMP:?lib.sh is sourced by tests/run.sh, which sets ORCA_TEST_TMP}
[ -d "$TMPDIR" ] || { echo "  FAIL: lib.sh: TMPDIR is not an existing directory: $TMPDIR"; exit 1; }
# safe_rm (#347), the one harness delete, checks against run.sh's real HOME, root and token: without them the file
# does not start.
. "$ORCA_SRC/tests/safe-rm.sh"
for v in ORCA_TEST_REAL_HOME ORCA_TEST_ROOT ORCA_TEST_TOKEN; do
  [ -n "${!v:-}" ] || { echo "  FAIL: lib.sh: $v is not set; tests/run.sh sets it"; exit 1; }
done; unset v
SANDBOX_HOME=$TMPDIR/home
export TMPDIR HOME=$SANDBOX_HOME; mkdir "$HOME"; unset CLAUDE_CONFIG_DIR
# codegraph and codebase-memory-mcp are stubbed: worktree up would index each temp repo into the real store.
mkdir "$TMPDIR/bin"; for t in codegraph codebase-memory-mcp; do printf '#!/bin/sh\nexit 0\n' > "$TMPDIR/bin/$t"; chmod +x "$TMPDIR/bin/$t"; done
export PATH="$TMPDIR/bin:$PATH"

fails=0
fail() { echo "  FAIL: $*"; fails=$((fails+1)); }
assert_eq() { [ "$1" = "$2" ] || fail "${3:-expected '$2', got '$1'}"; }
assert_contains() { grep -qF -- "$2" <<<"$1" || fail "${3:-'$2' not in: $1}"; }
assert_not_contains() { if grep -qF -- "$2" <<<"$1"; then fail "${3:-'$2' unexpectedly in: $1}"; fi; }
assert_status() { [ "$1" = "$2" ] || fail "${3:-exit $1, expected $2}"; }

# stop_file <reason>: setup the rest of the file relies on failed (#347), so the whole file stops, not just the case.
# The FAIL line goes to stderr: stdout may be a $(...) that dies with the file. In a run_case job it goes to fd 7,
# the file's own stderr, since the job's stderr is a buffer that dies unprinted with the file. Under run.sh, $$ in
# the file is the anchor's pid, which is the file's group id. That id cannot be handed out again while the group has a member, and a
# caller inside the group is one, so the KILL stays in the file's group. It assumes such a caller: a process that left
# the group (#354) and calls temp_dir once the anchor and the rest of the group are gone could KILL another group that
# was handed the id. No test does that. One KILL ends the test, its subshells, anything it left and the anchor, from
# inside a $(...) too; no .ok is written, so run.sh counts the file as a FAIL. Outside run.sh, a caller that leads its
# own group has that group KILLed; otherwise the kill fails and exit 1 ends the shell or subshell that called it.
# Builtins only: the temp-safety fixtures run it with a PATH of stubs alone.
stop_file() {
  if [ -n "${_rc_job:-}" ]; then printf '  FAIL: %s; stopping this test file\n' "$1" >&7
  else printf '  FAIL: %s; stopping this test file\n' "$1" >&2; fi
  kill -KILL -- "-$$" 2>/dev/null
  exit 1
}

# temp_dir <var>: mktemp -d into <var>, accepted only when the result is non-empty, a directory, and under this
# file's root ("$ORCA_TEST_TMP"/); anything else stops the file (#347: an empty one turned a sandbox's delete of
# its HOME into a delete of /home). It assigns by name instead of printing, because exit inside a $(...) ends only
# the substitution. Its locals carry a _temp_dir_ prefix so <var> never names one. Builtins only, apart from mktemp.
temp_dir() {
  local _temp_dir_v _temp_dir_s
  _temp_dir_v=$(mktemp -d); _temp_dir_s=$?
  if [ -n "${ORCA_TEST_TMP:-}" ] && [ -n "$_temp_dir_v" ] && [ -d "$_temp_dir_v" ]; then
    case $_temp_dir_v in "$ORCA_TEST_TMP"/?*) printf -v "$1" '%s' "$_temp_dir_v"; return 0;; esac
  fi
  stop_file "temp_dir: mktemp -d gave '$_temp_dir_v' (status $_temp_dir_s) under TMPDIR=${TMPDIR:-}"
}

# wrap_at <file> <name> [<body>]: <file>, a /bin/sh stub that hands a call on to the real <name> (#347). A path
# baked in from command -v looped forever where that path was a shim that runs the first <name> on its own PATH,
# since a stub PATH has the stub first. So the writer lists every <name> on the caller's PATH now, in order: an
# absolute entry's executable regular file, once (-ef drops /bin/rm beside /usr/bin/rm). The stub counts its own
# entries in the exported _orca_wrap_<name> and execs the next candidate each time, so a shim that runs the stub
# again moves it on, and with none left it exits 126 with a line saying so: a loop ends in a loud failure. With no
# candidate at all it exits 127. The marker is exported, so it reaches the real tool and every process it starts too:
# a child that runs the same <name> by PATH skips a candidate, or exits 126 when none is left (design.md Risks).
# <body> runs "$real", the candidate picked (default: exec "$real" "$@"). <name> keys the marker, so a name that is
# not a shell name is refused: the line on stderr, nothing written, status 1. Each candidate is written inside '...'
# with each ' as '\'', so any path is one word. Builtins only, apart from chmod; it names no path and no tool.
wrap_at() {
  local _wrap_at_f=$1 _wrap_at_n=$2 _wrap_at_b _wrap_at_p _wrap_at_e _wrap_at_c _wrap_at_s _wrap_at_q _wrap_at_r
  local _wrap_at_i=0 _wrap_at_l=()
  if [ $# -ge 3 ]; then _wrap_at_b=$3; else _wrap_at_b='exec "$real" "$@"'; fi
  case $_wrap_at_n in
    ''|[0-9]*|*[!A-Za-z0-9_]*) printf 'wrap: %s: not a shell name\n' "$_wrap_at_n" >&2; return 1;;
  esac
  _wrap_at_p=$PATH:
  while [ -n "$_wrap_at_p" ]; do
    _wrap_at_e=${_wrap_at_p%%:*}; _wrap_at_p=${_wrap_at_p#*:}
    case $_wrap_at_e in /*) ;; *) continue;; esac
    _wrap_at_c=$_wrap_at_e/$_wrap_at_n
    [ -f "$_wrap_at_c" ] && [ -x "$_wrap_at_c" ] || continue
    for _wrap_at_s in ${_wrap_at_l[@]+"${_wrap_at_l[@]}"}; do [ ! "$_wrap_at_c" -ef "$_wrap_at_s" ] || continue 2; done
    _wrap_at_l+=("$_wrap_at_c")
  done
  {
    printf '#!/bin/sh\ncase ${_orca_wrap_%s-0} in\n' "$_wrap_at_n"
    for _wrap_at_c in ${_wrap_at_l[@]+"${_wrap_at_l[@]}"}; do
      _wrap_at_q='' _wrap_at_r=$_wrap_at_c
      while :; do
        case $_wrap_at_r in
          *"'"*) _wrap_at_q=$_wrap_at_q${_wrap_at_r%%"'"*}"'\\''"; _wrap_at_r=${_wrap_at_r#*"'"};;
          *) break;;
        esac
      done
      printf "%s) _orca_wrap_%s=%s; export _orca_wrap_%s; real='%s';;\n" \
        "$_wrap_at_i" "$_wrap_at_n" "$((_wrap_at_i + 1))" "$_wrap_at_n" "$_wrap_at_q$_wrap_at_r"
      _wrap_at_i=$((_wrap_at_i + 1))
    done
    if [ "$_wrap_at_i" = 0 ]; then
      printf '*) echo "wrap: %s: not on the caller'\''s PATH" >&2; exit 127;;\n' "$_wrap_at_n"
    else
      printf '*) echo "wrap: %s: each %s on the caller'\''s PATH ran the sandbox'\''s %s again" >&2; exit 126;;\n' \
        "$_wrap_at_n" "$_wrap_at_n" "$_wrap_at_n"
    fi
    printf 'esac\n%s\n' "$_wrap_at_b"
  } > "$_wrap_at_f" && chmod +x "$_wrap_at_f"
}

# native <path> -> the path as git prints it: Git Bash's mktemp gives /tmp/..., git gives C:/....
# Identity where cygpath is absent.
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

# new_repo [config-json] -> path of a fresh repo on main with one commit, a bare origin and
# .orca/config.json. The repo sits alone in a temp dir, so worktrees orca-lc makes next to it
# (in its parent) stay inside that dir.
new_repo() {
  local d cfg='{"project":"proj","gate":"true"}'; temp_dir d; [ -n "${1:-}" ] && cfg="$1"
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
# outer subshell writes the status to .st, then makes .done, after the inner one ends however it ends. Bash 3.2: no
# wait -n, so the throttle waits for the oldest running job. Builtins only once the buffer dir exists, made here
# while PATH is still the real one: a case may run with a PATH of stubs (the temp-safety fixtures do). The jobs stay
# in the file's process group (no set -m, no setsid), so stop_file and run.sh's KILL of the group reach them (#347).
_rc_dir="$TMPDIR/.cases" _rc_n=0 _rc_shown=0; _rc_pids=() _rc_labels=()
mkdir "$_rc_dir"
# _rc_cat <file>: print <file>, a line at a time.
_rc_cat() { local l; while IFS= read -r l || [ -n "$l" ]; do printf '%s\n' "$l"; done < "$1"; }
# _rc_flush: print every finished job from the oldest unprinted one up to the first one still running.
_rc_flush() { local s
  while [ "$_rc_shown" -lt "$_rc_n" ] && [ -e "$_rc_dir/$_rc_shown.done" ]; do
    printf '%s\n' "${_rc_labels[_rc_shown]}"; _rc_cat "$_rc_dir/$_rc_shown.out"
    s=; read -r s < "$_rc_dir/$_rc_shown.st"; case $s in ''|*[!0-9]*) s=1;; esac
    fails=$((fails + (s > 99 ? 99 : s))); _rc_shown=$((_rc_shown + 1))
  done; }
# _rc_wait <n>: block until job n ends. An outer subshell killed before its marker counts as one failure,
# so the runner never waits on it forever.
# It must call plain wait, not builtin/command wait: run.test.sh's par.test.sh overrides wait to free its waiter.
_rc_wait() { wait "${_rc_pids[$1]}" 2>/dev/null
  [ -e "$_rc_dir/$1.done" ] || { echo "  FAIL: case job ended without a status" >> "$_rc_dir/$1.out"; echo 1 > "$_rc_dir/$1.st"; : > "$_rc_dir/$1.done"; }; }
# _rc_scan: one walk over the unprinted jobs; sets _rc_run to how many have no .done marker and _rc_old to the
# first of them (empty when none).
_rc_scan() { local i=$_rc_shown; _rc_run=0 _rc_old=''
  while [ "$i" -lt "$_rc_n" ]; do
    [ -e "$_rc_dir/$i.done" ] || { _rc_run=$((_rc_run + 1)); [ -n "$_rc_old" ] || _rc_old=$i; }; i=$((i + 1))
  done; }
# The job's own stderr is its buffer, so fd 7 keeps the file's stderr for stop_file, whose KILL means the buffer is
# never printed; _rc_job tells stop_file it runs in a job.
run_case() { local label=$1 n; shift
  _rc_flush; _rc_scan
  while [ "$_rc_run" -ge "${ORCA_TEST_JOBS:-1}" ]; do
    _rc_wait "$_rc_old"; _rc_flush; _rc_scan
  done
  n=$_rc_n
  # trap - INT: a background job ignores SIGINT by default, so Ctrl-C would leave it running.
  ( trap - INT; ( _rc_job=1; fails=0; "$@"; exit $((fails > 99 ? 99 : fails)) ) 7>&2 > "$_rc_dir/$n.out" 2>&1
    echo $? > "$_rc_dir/$n.st"; : > "$_rc_dir/$n.done" ) &
  _rc_pids[n]=$!; _rc_labels[n]=$label; _rc_n=$((n + 1))
  return 0; }
cases_done() {
  while [ "$_rc_shown" -lt "$_rc_n" ]; do
    _rc_scan; [ -z "$_rc_old" ] || _rc_wait "$_rc_old"; _rc_flush
  done
  return 0; }
