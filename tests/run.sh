#!/usr/bin/env bash
# Runs every tests/*.test.sh (or the *.test.sh files named; any other file is skipped) in its own shell. Exit 1 if any fails.
# A file passes only when it parses, runs to its end, and records no failed assert.
# Each file gets stdin from /dev/null and at most ORCA_TEST_TIMEOUT seconds (default 600, 0 for none), enforced
# with timeout or gtimeout when on PATH; a file past it is stopped and named. Ctrl-C stops the running file too.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
limit=${ORCA_TEST_TIMEOUT:-600} t=""
case $limit in ''|*[!0-9]*) echo "run.sh: ORCA_TEST_TIMEOUT must be whole seconds, got '$limit'"; exit 2;; esac
if [ "$limit" -gt 0 ]; then
  t=$(command -v timeout || command -v gtimeout) || echo "run.sh: no timeout or gtimeout on PATH, files run without a limit"
fi
# The runner owns every temp dir: file N gets $root/N as its TMPDIR, removed once the file ends,
# so a test that sets its own EXIT trap cannot leak it. $root/N.ok marks a file that passed.
root=$(mktemp -d); trap 'rm -rf "$root"' EXIT
total=0 bad=0 pid="" sig="" began=$SECONDS
# A signal to run.sh stops the running file's group too, then the run: 130 for INT, 143 for TERM.
trap 'sig=130; [ -z "$pid" ] || kill -TERM -- "-$pid" 2>/dev/null' INT
trap 'sig=143; [ -z "$pid" ] || kill -TERM -- "-$pid" 2>/dev/null' TERM
files=("$@"); [ ${#files[@]} -gt 0 ] || files=("$here"/*.test.sh)
for f in "${files[@]}"; do
  [ -z "$sig" ] || exit "$sig"
  # Only *.test.sh files run: lib.sh or run.sh itself, as orca-lc test-affected may pass them, would be sourced
  # with this loop's arguments and recurse without end (run.sh running run.sh).
  case $f in *.test.sh) ;; *) echo "== $(basename "$f")"; echo "  skipped: not a *.test.sh file"; continue;; esac
  total=$((total+1)); echo "== $(basename "$f")"
  if [ ! -f "$f" ]; then echo "  FAIL: no such file: $f"; bad=$((bad+1)); continue; fi
  if ! bash -n "$f"; then echo "  FAIL: syntax error"; bad=$((bad+1)); continue; fi
  # Runs from an empty temp dir, so a test that forgets to cd never touches this checkout.
  mkdir "$root/$total"
  # stdin is /dev/null, so a test that reads gets EOF instead of the caller's input or a terminal.
  # set -m: the file gets its own process group with default INT, as run_gate gives the gate in bin/orca-lc;
  # timeout, when there, keeps that group. A Ctrl-C or TERM to run.sh is forwarded there by the trap above.
  cmd=(bash -c '. "$1"; cd "$TMPDIR" || exit 1; . "$2"; [ "$fails" = 0 ] && : > "$3"' _ "$here/lib.sh" "$(realpath "$f")" "$root/$total.ok")
  [ -z "$t" ] || cmd=("$t" --kill-after=10s "${limit}s" "${cmd[@]}")
  start=$SECONDS
  set -m; ORCA_TEST_TMP="$root/$total" "${cmd[@]}" </dev/null & pid=$!; set +m
  # wait returns early on a trapped signal, so wait again until the file is gone; stderr dropped, as in run_gate,
  # so a killed file leaves no job-status line in the output.
  { while wait "$pid"; rc=$?; kill -0 "$pid"; do :; done; } 2>/dev/null
  pid=""
  rm -rf "$root/$total"
  [ -z "$sig" ] || exit "$sig"
  # Timed out: timeout ended it by TERM (124) or KILL after it (137) once the limit elapsed, as in run_gate;
  # a 124 or 137 before the limit is the file's own exit, judged by the .ok marker like any other.
  if [ -n "$t" ] && { [ "$rc" = 124 ] || [ "$rc" = 137 ]; } && [ $((SECONDS - start + 1)) -ge "$limit" ]; then
    echo "  FAIL: $(basename "$f") timed out after ${limit}s"; bad=$((bad+1))
  elif [ ! -e "$root/$total.ok" ]; then echo "  FAIL: failed asserts, or exited before its end"; bad=$((bad+1)); fi
  # Whole seconds from $SECONDS: bash 3.2 on macOS has no EPOCHREALTIME.
  echo "  took $((SECONDS - start))s"
done
echo "$((total-bad))/$total test files passed in $((SECONDS - began))s"
[ $total -gt 0 ] && [ $bad = 0 ]
