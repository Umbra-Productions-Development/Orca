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
safe_rm() {
  local dir=${1:-} base p why='' r='' b='' h='' m t=''
  if [ $# -ge 2 ]; then base=$2; else base=${ORCA_TEST_ROOT:-}; fi
  # <dir> with its trailing slashes dropped, so a link named "link/" is still seen as a link.
  p=$dir; while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
  if [ -z "$dir" ]; then why='no path given'
  elif [ -z "$base" ] && [ $# -ge 2 ]; then why='no base given'
  elif [ -z "$base" ]; then why='no base: ORCA_TEST_ROOT is empty'
  elif [ -z "${ORCA_TEST_TOKEN:-}" ]; then why='ORCA_TEST_TOKEN is empty'
  elif [ -z "${ORCA_TEST_REAL_HOME:-}" ]; then why='ORCA_TEST_REAL_HOME is empty'
  elif [ -L "$p" ]; then why='is a symlink'
  elif [ ! -e "$dir" ]; then return 0
  elif ! resolve_dir r "$dir"; then why='is not a directory'
  elif ! resolve_dir b "$base"; then why="its base is not a directory: $base"
  elif ! resolve_dir h "$ORCA_TEST_REAL_HOME"; then why="the real HOME is not a directory: $ORCA_TEST_REAL_HOME"
  elif [ "$r" = / ]; then why='is /'
  elif case $r in "$b"/?*) false;; *) true;; esac; then why="is not strictly under $b"
  elif [ "$r" = "$h" ]; then why='is the real HOME'
  elif case $h/ in "$r"/*) true;; *) false;; esac; then why='holds the real HOME'
  else
    m=$r/.orca-test-dir
    if [ -L "$m" ]; then why='its .orca-test-dir is a symlink'
    elif [ ! -e "$m" ]; then why='has no .orca-test-dir marker'
    elif [ ! -f "$m" ]; then why='its .orca-test-dir is not a regular file'
    else
      { read -r t < "$m"; } 2>/dev/null
      [ "$t" = "$ORCA_TEST_TOKEN" ] || why='its .orca-test-dir holds another token'
    fi
  fi
  if [ -n "$why" ]; then printf 'safe_rm: refused %s: %s\n' "$dir" "$why" >&2; return 1; fi
  rm -rf -- "$r"
}
