#!/usr/bin/env bash
# Runs every tests/*.test.sh (or the files named, each a *.test.sh) in its own shell. Exit 1 if any fails.
# A file passes only when it parses, runs to its end, and records no failed assert.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# The runner owns every temp dir: file N gets $root/N as its TMPDIR, removed once the file ends,
# so a test that sets its own EXIT trap cannot leak it. $root/N.ok marks a file that passed.
root=$(mktemp -d)
# A failed mktemp leaves root empty (#347): stop before any file runs and before the EXIT trap could remove it.
if [ -z "$root" ] || [ ! -d "$root" ]; then echo "run.sh: mktemp -d failed" >&2; exit 1; fi
trap 'rm -rf "$root"' EXIT
total=0 bad=0 pid=
# stop_running: end the running file's process group. TERM it, give it up to 10s, KILL what is left, then wait
# until the group is gone (polling reaps the shell: each sleep's exit runs bash's reaping). pid is cleared only
# then, so a later signal never reaches a group id that has since been reused.
stop_running() {
  local n=0
  kill -TERM -- "-$pid" 2>/dev/null
  while kill -0 -- "-$pid" 2>/dev/null; do
    if [ $n = 100 ]; then kill -KILL -- "-$pid" 2>/dev/null; fi
    n=$((n + 1)); sleep 0.1
  done
  { wait "$pid"; } 2>/dev/null
  pid=
}
# A signal reaches the file's group only when sent there: a tool killing this command sends TERM to run.sh's pid
# or group, and a closing terminal's HUP and Ctrl-C's INT go to the foreground group. So the handler ignores
# repeats, stops the running file, then exits 128+signal; the EXIT trap removes $root only after that.
on_signal() { trap '' TERM HUP INT; [ -z "$pid" ] || stop_running; exit "$1"; }
trap 'on_signal 143' TERM; trap 'on_signal 129' HUP; trap 'on_signal 130' INT
files=("$@"); [ ${#files[@]} -gt 0 ] || files=("$here"/*.test.sh)
for f in "${files[@]}"; do
  total=$((total+1)); echo "== $(basename "$f")"
  if [ ! -f "$f" ]; then echo "  FAIL: no such file: $f"; bad=$((bad+1)); continue; fi
  # Only a test is sourced (#347): handed run.sh itself, as test-affected did, run.sh ran again on the same
  # arguments until fork failed. Its name and its real path's name must both end in .test.sh, so a x.test.sh
  # link to a harness file is refused too.
  rp=$(realpath "$f")
  case $f in *.test.sh) ;; *) rp=;; esac
  case $rp in *.test.sh) ;; *) echo "  FAIL: not a test file: $f"; bad=$((bad+1)); continue;; esac
  if ! bash -n "$f"; then echo "  FAIL: syntax error"; bad=$((bad+1)); continue; fi
  # Runs from an empty temp dir, so a test that forgets to cd never touches this checkout.
  mkdir "$root/$total"
  # As run_gate starts the gate: set -m gives the file's shell its own process group, so its pid is the group id
  # ($$ in the file, which stop_file kills) and INT is at its default (a job started without it ignores INT, and
  # so do its children). stdin is /dev/null, so a file in a background group never stops on a terminal read.
  # wait's stderr is dropped: a file killed by a signal would otherwise get bash's job-status line in the output.
  set -m
  ORCA_TEST_TMP="$root/$total" bash -c '. "$1"; cd "$TMPDIR" || exit 1; . "$2"; [ "$fails" = 0 ] && : > "$3"' _ "$here/lib.sh" "$rp" "$root/$total.ok" </dev/null & pid=$!
  set +m
  { wait "$pid"; } 2>/dev/null
  # The file's shell is gone; a child it left running is stopped before its temp dir goes.
  if kill -0 -- "-$pid" 2>/dev/null; then stop_running; fi
  pid=
  rm -rf "$root/$total"
  [ -e "$root/$total.ok" ] || { echo "  FAIL: failed asserts, or exited before its end"; bad=$((bad+1)); }
done
echo "$((total-bad))/$total test files passed"
[ $total -gt 0 ] && [ $bad = 0 ]
