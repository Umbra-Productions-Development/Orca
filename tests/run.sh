#!/usr/bin/env bash
# Runs every tests/*.test.sh (or the files named) in its own shell. Exit 1 if any fails.
# A file passes only when it parses, runs to its end, and records no failed assert.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
# The job count is worked out once and exported, so every file and its case runner (lib.sh) see the same one:
# ORCA_TEST_JOBS when set, else the machine's CPU count, else 1.
if [ -n "${ORCA_TEST_JOBS:-}" ]; then
  [[ $ORCA_TEST_JOBS =~ ^[1-9][0-9]*$ ]] || { echo "run.sh: ORCA_TEST_JOBS must be a positive integer, got '$ORCA_TEST_JOBS'" >&2; exit 1; }
else
  ORCA_TEST_JOBS=1
  for c in "nproc" "getconf _NPROCESSORS_ONLN" "sysctl -n hw.ncpu"; do
    # $c is unquoted on purpose: a command and its arguments.
    v=$($c 2>/dev/null) && [[ $v =~ ^[1-9][0-9]*$ ]] && { ORCA_TEST_JOBS=$v; break; }
  done
fi
export ORCA_TEST_JOBS
# The runner owns every temp dir: file N gets $root/N as its TMPDIR, removed once the file ends,
# so a test that sets its own EXIT trap cannot leak it. $root/N.ok marks a file that passed.
root=$(mktemp -d); trap 'rm -rf "$root"' EXIT
total=0 bad=0 shown=0 pids=()
files=("$@"); [ ${#files[@]} -gt 0 ] || files=("$here"/*.test.sh)
# run_file <n> <file>: one file's run, its output going to $root/<n>.log. It passes only by writing $root/<n>.ok.
run_file() {
  echo "== $(basename "$2")"
  if [ ! -f "$2" ]; then echo "  FAIL: no such file: $2"; return; fi
  if ! bash -n "$2"; then echo "  FAIL: syntax error"; return; fi
  # Runs from an empty temp dir, so a test that forgets to cd never touches this checkout.
  mkdir "$root/$1"
  ORCA_TEST_TMP="$root/$1" bash -c '. "$1"; cd "$TMPDIR" || exit 1; . "$2"; cases_done; [ "$fails" = 0 ] && : > "$3"' _ "$here/lib.sh" "$(realpath "$2")" "$root/$1.ok"
  rm -rf "$root/$1"
  [ -e "$root/$1.ok" ] || echo "  FAIL: failed asserts, or exited before its end"
}
# Up to ORCA_TEST_JOBS files run at once, as lib.sh's run_case runs cases: a file is finished once its .done
# marker exists, written after run_file ends. flush prints every finished file, whole, from the oldest unprinted
# one up to the first still running; the throttle waits for the oldest running file (bash 3.2 has no wait -n).
flush() {
  while [ "$shown" -lt "$total" ] && [ -e "$root/$((shown + 1)).done" ]; do
    shown=$((shown + 1)); cat "$root/$shown.log"; [ -e "$root/$shown.ok" ] || bad=$((bad + 1))
  done; }
running() { local i=$((shown + 1)) r=0
  while [ "$i" -le "$total" ]; do [ -e "$root/$i.done" ] || r=$((r + 1)); i=$((i + 1)); done; echo "$r"; }
# wait_oldest: block until the oldest running file ends. One killed before its marker gets one (and no .ok, so it
# fails), so the runner never waits on it forever.
wait_oldest() { local i=$((shown + 1))
  while [ "$i" -le "$total" ] && [ -e "$root/$i.done" ]; do i=$((i + 1)); done
  [ "$i" -le "$total" ] || return 0
  wait "${pids[i]}" 2>/dev/null; [ -e "$root/$i.done" ] || : > "$root/$i.done"; }
for f in "${files[@]}"; do
  flush
  while [ "$(running)" -ge "$ORCA_TEST_JOBS" ]; do wait_oldest; flush; done
  total=$((total+1))
  # trap - INT: a background job ignores SIGINT by default, so Ctrl-C would leave the file running.
  ( trap - INT; run_file "$total" "$f" > "$root/$total.log" 2>&1; : > "$root/$total.done" ) &
  pids[total]=$!
done
while [ "$shown" -lt "$total" ]; do wait_oldest; flush; done
echo "$((total-bad))/$total test files passed"
[ $total -gt 0 ] && [ $bad = 0 ]
