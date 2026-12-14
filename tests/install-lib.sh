# install.sh test machinery, moved from tests/install.test.sh: the sandbox each case runs in, install.sh's run,
# and the one/both case runners. Sourced after lib.sh; the name has no .test.sh ending, so run.sh never runs it.

# The external commands install.sh's header comment names, wrapped from the real PATH. uname is a stub, and the
# required tools claude gh herdr and the installer launchers are stubs too.
INSTALL_CMDS="awk basename cat chmod cmp cp cut dirname find git jq ln mkdir mktemp mv readlink rm rmdir sort tr sha256sum"
links_ok=0
_p=$(mktemp -d); : > "$_p/f"; ln -s "$_p/f" "$_p/l" 2>/dev/null; [ -L "$_p/l" ] && links_ok=1; rm -rf "$_p"

wrap() { printf '#!/bin/sh\nexec "%s" "$@"\n' "${2:-$(command -v "$1")}" > "$d/bin/$1"; chmod +x "$d/bin/$1"; }
stub() { printf '#!/bin/sh\n%s\n' "$2" > "$d/bin/$1"; chmod +x "$d/bin/$1"; }

# sandbox <mode>: $d, HOME, PATH stubs, $d/src. Returns 1 (after printing SKIP) for link mode without symlinks, and
# for nothing else: a temp dir or a build step that fails stops the file (#347), since the case would run on it.
sandbox() {
  mode=$1
  if [ "$mode" = link ] && [ $links_ok = 0 ]; then echo "  SKIP link mode: no symlinks"; return 1; fi
  temp_dir d; mkdir -p "$d/bin" "$d/home" || stop_file "sandbox: mkdir -p $d/bin $d/home failed"
  export HOME="$d/home"; unset XDG_STATE_HOME CLAUDE_CONFIG_DIR ORCA_INSTALL_PROMPT_STDIN ORCA_TEST_PLUGINS ORCA_TEST_PLUGIN_LIST_STATUS
  export ORCA_TEST_UNAME=Linux
  local c; for c in $INSTALL_CMDS; do wrap "$c"; done
  if [ "$mode" = copy ]; then
    printf '#!/bin/sh\n[ "$1" = -s ] && shift\nexec "%s" -R "$@"\n' "$(command -v cp)" > "$d/bin/ln"
  fi
  stub gh 'exit 0'; stub herdr 'exit 0'
  stub uname 'echo "${ORCA_TEST_UNAME:-Linux}"'
  stub claude "if [ \"\$1 \$2\" = 'plugin list' ]; then [ -n \"\${ORCA_TEST_PLUGINS:-}\" ] && printf '%s\\n' \"\$ORCA_TEST_PLUGINS\"; exit \${ORCA_TEST_PLUGIN_LIST_STATUS:-0}; fi
if [ \"\$1 \$2\" = 'plugin install' ]; then echo \"claude \$*\" >> '$d/calls'; fi
exit 0"
  for c in npm brew go pipx uv curl; do stub "$c" "echo \"\$(basename \"\$0\") \$*\" >> '$d/calls'"; done
  git clone -q "$ORCA_SRC" "$d/src" || stop_file "sandbox: git clone into $d/src failed"
  rm -rf "$d/src/bin" "$d/src/hooks" "$d/src/skills" "$d/src/agents" || stop_file "sandbox: rm -rf of the clone's copied dirs failed"
  cp -R "$ORCA_SRC/install.sh" "$ORCA_SRC/bin" "$ORCA_SRC/hooks" "$ORCA_SRC/skills" "$ORCA_SRC/agents" "$d/src/" || stop_file "sandbox: cp -R into $d/src failed"
  SRC=$d/src C=$HOME/.claude M=$HOME/.local/state/orca/install.manifest
  case $HOME in "$d"/?*) ;; *) stop_file "sandbox: HOME is outside the sandbox: $HOME";; esac
}
# guard: $d is set and $CLAUDE_CONFIG_DIR, when a case sets it, is inside the sandbox. Otherwise the case fails and
# its subshell exits, so install.sh never runs: inst is never called inside a $(...) or a pipeline.
guard() {
  if [ -z "${d:-}" ]; then fail "guard: the sandbox dir is empty"; exit 1; fi
  if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
    case $CLAUDE_CONFIG_DIR in "$d"/?*) ;; *) fail "CLAUDE_CONFIG_DIR outside the sandbox: $CLAUDE_CONFIG_DIR"; exit 1;; esac
  fi
}

# reset_home: an empty $HOME again, for a case's next install.sh run. The one place a case removes $HOME (#347: with
# an empty $d, HOME was /home): it stops the file unless $d is under this file's root and still a directory, and
# $HOME is under $d.
reset_home() {
  if [ -z "${ORCA_TEST_TMP:-}" ] || [ -z "${d:-}" ] || [ ! -d "$d" ]; then
    stop_file "reset_home: no sandbox dir: d='${d:-}'"
  fi
  case $d in "$ORCA_TEST_TMP"/?*) ;; *) stop_file "reset_home: the sandbox dir is outside this file's root: $d";; esac
  case ${HOME:-} in "$d"/?*) ;; *) stop_file "reset_home: HOME is outside the sandbox: '${HOME:-}'";; esac
  rm -rf "$HOME"; mkdir -p "$HOME"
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

# one <case> <mode> [args]: run a case in a subshell with its own sandbox; both <case> runs it in copy and link mode.
one() { local c=$1 m=$2; shift 2; echo "-- $c ($m)"
  ( fails=0; sandbox "$m" || exit 0; trap 'rm -rf "$d"' EXIT; "$c" "$@"; [ "$fails" -lt 100 ] || fails=99; exit "$fails" )
  fails=$((fails + $?)); }
both() { one "$1" copy "${@:2}"; one "$1" link "${@:2}"; }
