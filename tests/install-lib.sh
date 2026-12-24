# install.sh test machinery, moved from tests/install.test.sh: the sandbox each case runs in, install.sh's run,
# and the one/both case runners. Sourced after lib.sh; the name has no .test.sh ending, so run.sh never runs it.
# Run or sourced any other way, it stops at the test files' guard line, before the links_ok probe writes anything.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }

# The external commands install.sh's header comment names, wrapped from the real PATH. uname is a stub, and the
# required tools claude gh herdr and the installer launchers are stubs too.
INSTALL_CMDS="awk basename cat chmod cmp cp cut dirname find git jq ln mkdir mktemp mv readlink rm rmdir sort tr sha256sum"
links_ok=0
# The probe's dir is left for the file's dir to take: the harness deletes only through safe_rm (#347).
temp_dir _p; : > "$_p/f"; ln -s "$_p/f" "$_p/l" 2>/dev/null; [ -L "$_p/l" ] && links_ok=1

wrap() { wrap_at "$d/bin/$1" "$1"; }
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$d/bin/$1"; chmod +x "$d/bin/$1"; }

# point_home <dir>: the sandbox HOME is <dir> from here on: SANDBOX_HOME, the exported HOME install.sh reads, and
# the config dir C and manifest M under it.
point_home() {
  SANDBOX_HOME=$1; export HOME=$SANDBOX_HOME
  C=$HOME/.claude M=$HOME/.local/state/orca/install.manifest
}

# sandbox <mode>: $d, marked with the run's token so one() can delete it through safe_rm, HOME, PATH stubs, $d/src.
# Returns 1 (after printing SKIP) for link mode without symlinks, and for nothing else: a temp dir or a build step
# that fails stops the file (#347), since the case would run on it.
sandbox() {
  mode=$1
  if [ "$mode" = link ] && [ $links_ok = 0 ]; then echo "  SKIP link mode: no symlinks"; return 1; fi
  temp_dir d; printf '%s\n' "$ORCA_TEST_TOKEN" > "$d/.orca-test-dir" || stop_file "sandbox: cannot mark $d"
  mkdir -p "$d/bin" "$d/home" || stop_file "sandbox: mkdir -p $d/bin $d/home failed"
  point_home "$d/home"; reset_home_n=0
  unset XDG_STATE_HOME CLAUDE_CONFIG_DIR ORCA_INSTALL_PROMPT_STDIN ORCA_TEST_PLUGINS ORCA_TEST_PLUGIN_LIST_STATUS
  export ORCA_TEST_UNAME=Linux
  local c; for c in $INSTALL_CMDS; do wrap "$c"; done
  if [ "$mode" = copy ]; then
    wrap_at "$d/bin/ln" cp '[ "$1" = -s ] && shift; exec "$real" -R "$@"'
  fi
  stub gh 'exit 0'; stub herdr 'exit 0'
  stub uname 'echo "${ORCA_TEST_UNAME:-Linux}"'
  stub claude "if [ \"\$1 \$2\" = 'plugin list' ]; then [ -n \"\${ORCA_TEST_PLUGINS:-}\" ] && printf '%s\\n' \"\$ORCA_TEST_PLUGINS\"; exit \${ORCA_TEST_PLUGIN_LIST_STATUS:-0}; fi
if [ \"\$1 \$2\" = 'plugin install' ]; then echo \"claude \$*\" >> '$d/calls'; fi
exit 0"
  for c in npm brew go pipx uv curl; do stub "$c" "echo \"\$(basename \"\$0\") \$*\" >> '$d/calls'"; done
  git clone -q "$ORCA_SRC" "$d/src" || stop_file "sandbox: git clone into $d/src failed"
  # The clone's committed copies make way for the checkout's own, moved aside rather than deleted (#347).
  mkdir "$d/clone-dirs" || stop_file "sandbox: mkdir $d/clone-dirs failed"
  mv "$d/src/bin" "$d/src/hooks" "$d/src/skills" "$d/src/agents" "$d/clone-dirs/" ||
    stop_file "sandbox: mv of the clone's copied dirs into $d/clone-dirs failed"
  cp -R "$ORCA_SRC/install.sh" "$ORCA_SRC/bin" "$ORCA_SRC/hooks" "$ORCA_SRC/skills" "$ORCA_SRC/agents" "$d/src/" || stop_file "sandbox: cp -R into $d/src failed"
  SRC=$d/src
  case $HOME in "$d"/?*) ;; *) stop_file "sandbox: HOME is outside the sandbox: $HOME";; esac
}
# guard: before every inst, the case fails and its subshell exits, so install.sh never runs (#347: install.sh
# --uninstall deletes under HOME), unless $d is set and resolves, the real HOME (ORCA_TEST_REAL_HOME) resolves, HOME
# resolves, CLAUDE_CONFIG_DIR, when a case sets it, is absolute and resolves through its nearest existing dir, and
# each of HOME and CLAUDE_CONFIG_DIR passes guard_dir. inst is never called inside a $(...) or a pipeline, so the
# exit ends the case. Builtins only.
guard() {
  local _guard_s='' _guard_r='' _guard_h='' _guard_c='' _guard_p _guard_t='' _guard_n
  if [ -z "${d:-}" ]; then fail "guard: the sandbox dir is empty"; exit 1; fi
  resolve_dir _guard_s "$d" || { fail "guard: the sandbox dir is not a directory: $d"; exit 1; }
  resolve_dir _guard_r "${ORCA_TEST_REAL_HOME:-}" ||
    { fail "guard: the real HOME is not a directory: '${ORCA_TEST_REAL_HOME:-}'"; exit 1; }
  resolve_dir _guard_h "${HOME:-}" || { fail "guard: HOME is not a directory: '${HOME:-}'"; exit 1; }
  guard_dir HOME "$HOME" "$_guard_h" "$_guard_s" "$_guard_r"
  [ -n "${CLAUDE_CONFIG_DIR:-}" ] || return 0
  # Some cases set CLAUDE_CONFIG_DIR before the dir exists, so it resolves through its nearest existing dir: trailing
  # slashes dropped, then its last components stripped until what is left exists (empty is /), and the stripped
  # tail put back. A stripped . or .. is refused, since mkdir -p would follow it. A dangling symlink in the tail is
  # judged by its own path; mkdir -p fails on it.
  case $CLAUDE_CONFIG_DIR in /*) ;; *) fail "guard: CLAUDE_CONFIG_DIR is not absolute: $CLAUDE_CONFIG_DIR"; exit 1;; esac
  _guard_p=$CLAUDE_CONFIG_DIR
  while [ "${#_guard_p}" -gt 1 ] && [ "${_guard_p%/}" != "$_guard_p" ]; do _guard_p=${_guard_p%/}; done
  while [ -n "$_guard_p" ] && [ ! -d "$_guard_p" ]; do
    _guard_n=${_guard_p##*/}; _guard_p=${_guard_p%/*}
    case $_guard_n in
      .|..) fail "guard: CLAUDE_CONFIG_DIR has . or .. past its nearest existing dir: $CLAUDE_CONFIG_DIR"; exit 1;;
      '') ;;
      *) _guard_t=/$_guard_n$_guard_t;;
    esac
  done
  resolve_dir _guard_c "${_guard_p:-/}" ||
    { fail "guard: CLAUDE_CONFIG_DIR does not resolve: $CLAUDE_CONFIG_DIR"; exit 1; }
  _guard_c=${_guard_c%/}$_guard_t
  guard_dir CLAUDE_CONFIG_DIR "$CLAUDE_CONFIG_DIR" "${_guard_c:-/}" "$_guard_s" "$_guard_r"
}
# guard_dir <NAME> <value> <resolved value> <resolved $d> <resolved real HOME>: guard's one check for HOME and
# CLAUDE_CONFIG_DIR. The value is neither the real HOME nor a dir above it, and lies strictly under $d; otherwise the
# case fails and its subshell exits.
guard_dir() {
  if [ "$3" = "$5" ]; then fail "guard: $1 is the real HOME: $2"; exit 1; fi
  case $5/ in "${3%/}"/*) fail "guard: $1 is above the real HOME: $2"; exit 1;; esac
  case $3 in "$4"/?*) ;; *) fail "guard: $1 is outside the sandbox: $2"; exit 1;; esac
}

# reset_home: a new empty HOME for a case's next install.sh run. It deletes nothing (#347: with an empty $d, a
# delete of HOME once named /home): it makes the next $d/home.<n>, n counting from 1 in the case's shell, and points
# SANDBOX_HOME, HOME, C and M at it. The old home stays in $d until one() deletes $d. It stops the file unless $d is
# under this file's root and still a directory, SANDBOX_HOME is under $d, and the new dir did not exist. It must run
# in the case's own shell, never in a $(...), to re-point the variables.
reset_home() {
  if [ -z "${ORCA_TEST_TMP:-}" ] || [ -z "${d:-}" ] || [ ! -d "$d" ]; then
    stop_file "reset_home: no sandbox dir: d='${d:-}'"
  fi
  case $d in "$ORCA_TEST_TMP"/?*) ;; *) stop_file "reset_home: the sandbox dir is outside this file's root: $d";; esac
  case ${SANDBOX_HOME:-} in "$d"/?*) ;; *) stop_file "reset_home: SANDBOX_HOME is outside the sandbox: '${SANDBOX_HOME:-}'";; esac
  reset_home_n=$((${reset_home_n:-0} + 1))
  mkdir "$d/home.$reset_home_n" || stop_file "reset_home: mkdir $d/home.$reset_home_n failed"
  point_home "$d/home.$reset_home_n"
}

# inst [flags]: run $SRC/install.sh (default $d/src); sets out (stdout), err (stderr), st. Stdin is /dev/null unless
# IN=- (the caller's stdin, for prompt tests).
inst() {
  guard
  if [ "${IN:-}" = - ]; then out=$(PATH="$d/bin" "$BASH" "$SRC/install.sh" "$@" 2>"$d/err"); st=$?
  else out=$(PATH="$d/bin" "$BASH" "$SRC/install.sh" "$@" </dev/null 2>"$d/err"); st=$?; fi
  err=$(cat "$d/err")
  [ "$st" != 127 ] || fail "install.sh exited 127 (a command missing from the sandbox): $err"
}

# one <case> <mode> [args]: run a case as a run_case job (lib.sh) with its own sandbox; both <case> runs it in copy
# and link mode. Cases run in parallel; each one's output prints whole, in order, and its failures add to fails.
# The sandbox goes through safe_rm when the job exits; a refusal keeps it and stops the file.
one_body() { sandbox "$2" || exit 0; trap 'safe_rm "$d" || stop_file "one: kept the sandbox $d"' EXIT
  local c=$1; shift 2; "$c" "$@"; }
one() { run_case "-- $1 ($2)" one_body "$@"; }
both() { one "$1" copy "${@:2}"; one "$1" link "${@:2}"; }
