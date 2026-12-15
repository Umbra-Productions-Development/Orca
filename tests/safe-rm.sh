# The one guarded delete for the test harness (#347). Sourced by tests/run.sh and tests/lib.sh; never run as a
# test, since its name does not end in .test.sh. Every directory run.sh, lib.sh or install-lib.sh deletes goes
# through safe_rm, and case 7 of temp-safety.test.sh fails on any other harness delete. Builtins only, apart from the
# one delete safe_rm makes by the bare name, so a recording stub first on PATH stands in for it.

# resolve_dir <var> <dir>: <dir>'s real path, every symlink followed, into <var>; returns 1, leaving <var> as it
# was, when <dir> is not a directory. cd -P and pwd -P run in a subshell; CDPATH is cleared so cd prints nothing,
# and the trailing x keeps a name that ends in a newline whole. Its locals carry a _resolve_dir_ prefix so <var>
# never names one.
resolve_dir() {
  local _resolve_dir_p
  [ -n "${2:-}" ] && [ -d "$2" ] || return 1
  _resolve_dir_p=$(CDPATH='' cd -P -- "$2" && pwd -P && echo x) || return 1
  _resolve_dir_p=${_resolve_dir_p%$'\n'x}
  [ -n "$_resolve_dir_p" ] || return 1
  printf -v "$1" '%s' "$_resolve_dir_p"
}

# safe_rm <dir> [<base>]: delete <dir> only when it is a real directory strictly under <base> (default
# ORCA_TEST_ROOT, the run's root) that holds the run's marker, .orca-test-dir with ORCA_TEST_TOKEN as its first line,
# and is neither / nor the real HOME (ORCA_TEST_REAL_HOME) nor a dir above it. All paths are compared resolved. A
# path that does not exist is already gone: status 0, nothing deleted. Every check runs before the delete. A refusal
# prints "safe_rm: refused <dir>: <reason>" on stderr and returns 1; the caller decides what a refusal stops.
# Its locals carry a _safe_rm_ prefix: run.sh's signal handler can run inside it, and bash's locals are dynamic, so
# a plain base or root here would hide run.sh's own. No redirection sits on a compound command here, and the token
# read is a simple command, so a handler that runs inside it keeps run.sh's stderr.
safe_rm() {
  local _safe_rm_d=${1:-} _safe_rm_b _safe_rm_p _safe_rm_why='' _safe_rm_r='' _safe_rm_rb='' _safe_rm_h='' _safe_rm_m _safe_rm_t=''
  if [ $# -ge 2 ]; then _safe_rm_b=$2; else _safe_rm_b=${ORCA_TEST_ROOT:-}; fi
  # <dir> with its trailing slashes dropped, so a link named "link/" is still seen as a link.
  _safe_rm_p=$_safe_rm_d; while [ "${#_safe_rm_p}" -gt 1 ] && [ "${_safe_rm_p%/}" != "$_safe_rm_p" ]; do _safe_rm_p=${_safe_rm_p%/}; done
  if [ -z "$_safe_rm_d" ]; then _safe_rm_why='no path given'
  elif [ -z "$_safe_rm_b" ] && [ $# -ge 2 ]; then _safe_rm_why='no base given'
  elif [ -z "$_safe_rm_b" ]; then _safe_rm_why='no base: ORCA_TEST_ROOT is empty'
  elif [ -z "${ORCA_TEST_TOKEN:-}" ]; then _safe_rm_why='ORCA_TEST_TOKEN is empty'
  elif [ -z "${ORCA_TEST_REAL_HOME:-}" ]; then _safe_rm_why='ORCA_TEST_REAL_HOME is empty'
  elif [ -L "$_safe_rm_p" ]; then _safe_rm_why='is a symlink'
  elif [ ! -e "$_safe_rm_d" ]; then return 0
  elif ! resolve_dir _safe_rm_r "$_safe_rm_d"; then _safe_rm_why='is not a directory'
  elif ! resolve_dir _safe_rm_rb "$_safe_rm_b"; then _safe_rm_why="its base is not a directory: $_safe_rm_b"
  elif ! resolve_dir _safe_rm_h "$ORCA_TEST_REAL_HOME"; then _safe_rm_why="the real HOME is not a directory: $ORCA_TEST_REAL_HOME"
  elif [ "$_safe_rm_r" = / ]; then _safe_rm_why='is /'
  elif case $_safe_rm_r in "$_safe_rm_rb"/?*) false;; *) true;; esac; then _safe_rm_why="is not strictly under $_safe_rm_rb"
  elif [ "$_safe_rm_r" = "$_safe_rm_h" ]; then _safe_rm_why='is the real HOME'
  elif case $_safe_rm_h/ in "$_safe_rm_r"/*) true;; *) false;; esac; then _safe_rm_why='holds the real HOME'
  else
    _safe_rm_m=$_safe_rm_r/.orca-test-dir
    if [ -L "$_safe_rm_m" ]; then _safe_rm_why='its .orca-test-dir is a symlink'
    elif [ ! -e "$_safe_rm_m" ]; then _safe_rm_why='has no .orca-test-dir marker'
    elif [ ! -f "$_safe_rm_m" ]; then _safe_rm_why='its .orca-test-dir is not a regular file'
    else
      read -r _safe_rm_t 2>/dev/null < "$_safe_rm_m"
      [ "$_safe_rm_t" = "$ORCA_TEST_TOKEN" ] || _safe_rm_why='its .orca-test-dir holds another token'
    fi
  fi
  if [ -n "$_safe_rm_why" ]; then printf 'safe_rm: refused %s: %s\n' "$_safe_rm_d" "$_safe_rm_why" >&2; return 1; fi
  rm -rf -- "$_safe_rm_r"
}
