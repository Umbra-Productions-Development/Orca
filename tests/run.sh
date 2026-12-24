#!/usr/bin/env bash
# Runs every tests/*.test.sh (or the files named, each a *.test.sh) in its own shell. Exit 1 if any fails.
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
# A run.sh that ignores TERM cannot be stopped the way tools stop a command (#347), so it does not start. The probe
# inherits this shell's dispositions and prints "ignored" only when TERM is ignored. It is captured: run as a plain
# command it makes bash print a "Terminated" job-status line on every run. trap -p cannot tell, since bash 3.2 prints
# nothing for a signal ignored on entry. INT and HUP are not checked: a background start without job control ignores
# INT, and nohup ignores HUP, and both are legitimate.
if [ "$("$BASH" -c 'kill -TERM $$; echo ignored' 2>/dev/null)" = ignored ]; then
  echo "run.sh: TERM is ignored on entry; not started" >&2; exit 1
fi
. "$here/safe-rm.sh"
# What safe_rm checks (#347), exported to every file. ORCA_TEST_REAL_HOME is this shell's HOME, resolved before any
# file replaces HOME, and always this shell's own: an inherited value is overwritten. ORCA_TEST_TOKEN is this run's
# random token, which every dir it may delete holds in its .orca-test-dir marker. ORCA_TEST_ROOT is the run's root.
ORCA_TEST_REAL_HOME=
resolve_dir ORCA_TEST_REAL_HOME "${HOME:-}" || { echo "run.sh: HOME is not an existing directory" >&2; exit 1; }
export ORCA_TEST_REAL_HOME
ORCA_TEST_TOKEN=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
case $ORCA_TEST_TOKEN in *[!0-9a-f]*) ORCA_TEST_TOKEN=;; esac
[ ${#ORCA_TEST_TOKEN} = 32 ] || { echo "run.sh: cannot make a run token" >&2; exit 1; }
export ORCA_TEST_TOKEN
base=
resolve_dir base "${TMPDIR:-/tmp}" || { echo "run.sh: TMPDIR is not an existing directory: ${TMPDIR:-/tmp}" >&2; exit 1; }
# The runner owns every temp dir: file N gets $root/N as its TMPDIR, deleted through safe_rm once the file ends,
# so a test that sets its own EXIT trap cannot leak it. $root/N.ok marks a file that passed.
root=$(mktemp -d)
# A failed mktemp leaves root empty (#347): stop before any file runs, deleting nothing. The root, resolved, must
# lie strictly under the resolved TMPDIR; from here on root is that resolved path.
if [ -z "$root" ] || [ ! -d "$root" ]; then echo "run.sh: mktemp -d failed" >&2; exit 1; fi
rr=; resolve_dir rr "$root" || { echo "run.sh: mktemp -d failed" >&2; exit 1; }
case $rr in "$base"/?*) ;; *) echo "run.sh: mktemp -d gave a dir outside $base: $root" >&2; exit 1;; esac
root=$rr ORCA_TEST_ROOT=$rr; export ORCA_TEST_ROOT
printf '%s\n' "$ORCA_TEST_TOKEN" > "$root/.orca-test-dir" || { echo "run.sh: cannot mark $root" >&2; exit 1; }
# keep_root: safe_rm refused a dir of this run, or a file's dir could not be marked, so nothing here is deleted.
# Say so and exit 1.
keep_root() { echo "run.sh: kept $root" >&2; exit 1; }
# Slots (#340). Each file runs in a slot: a subshell of run.sh started as a plain background job, with no set -m, so
# in run.sh's own group. Up to ORCA_TEST_JOBS slots run at once. A slot starts its file's anchor (below) as its only
# job, waits for it, deletes the file's dir and writes its entry's markers. run.sh starts no job but slots.
#
# There is no EXIT trap. The root goes in exactly two places, the normal end and on_signal, and in both only after
# every slot has ended. A file's own delete comes only after its slot's wait %% has reaped the file's anchor, and the
# anchor ends only by a KILL of its whole group, its own or run.sh's, or before it runs the file. So nothing is
# deleted under a file that still runs, unless the anchor alone, or its slot alone, gets a KILL or a signal it does
# not trap from outside run.sh (the OOM killer, for one): its test then runs on while its dir goes (design.md Risks).
# Any other end of run.sh keeps the root in TMPDIR.
#
# Signals. A signal reaches a running file's group only when sent there: a tool killing this command sends TERM to
# run.sh's pid or group, and a closing terminal's HUP and Ctrl-C's INT go to the foreground group, which holds run.sh
# and its slots but no anchor. So run.sh and each slot trap the 19 signals in sigs. Not every catchable signal whose
# default ends a script is listed: IO, PWR, STKFLT and the real-time signals end run.sh with the root kept. Each
# handler ignores the 19 first, so a repeat cannot run it twice.
# - A slot's handler, slot_signal, stops its file: it KILLs the anchor's group through its own job table, waits for
#   it, then sends the same signal to run.sh ($$ in a subshell is run.sh's pid), so a signal sent to a slot alone
#   stops the run too, and exits 128+signal. In a slot, %% names the file's anchor from its start, and while the
#   anchor is alive it holds its group id, which therefore cannot be handed out again. Once the anchor's job has
#   left the table, %% is "no such job" and nothing is sent. Between the anchor's death and that, %% still names the
#   dead anchor's group id, in two windows (design.md Risks): from bash's reap of the anchor to the wait %% that
#   reports it, and, on bash 5.3.20 but not 5.2.15, from that wait to bash's next fork. A slot starts no other job.
# - run.sh's on_signal stops every slot (stop_slots): TERM to each job in its table, then a wait for them all. A slot
#   is a job without job control, and bash signals such a job only while its process lives, so a slot already dead
#   is sent nothing and a reused pid is never hit. Then it prints the output still buffered, deletes the root, and
#   exits 128+signal, with no FAIL line and no summary.
# A KILL cannot be caught, blocked or ignored, so the wait after it returns once the anchor is dead.
#
# The handler runs inside whatever run.sh was doing, with that command's redirections in force when it is a
# function call or a compound command. So in run.sh and every function it calls, a redirection sits only on a builtin
# or an external command, never on a function call, a { ...; } group or a loop: the handler's lines then reach
# run.sh's own stderr. The one exception is a slot's redirection to its log, which sits on the background subshell:
# that runs in the slot, never in run.sh. And bash's locals are dynamic, so no function run.sh or a slot calls makes
# root or base local (safe_rm's locals carry a _safe_rm_ prefix); a signal at a file's own delete runs the slot's
# handler inside safe_rm.
sigs='HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS'
# stop_slots: ignore the 19, so neither a repeat nor a slot's forwarded signal runs a handler again, then TERM each
# slot job (job numbers run from 1 up to the slots started) and wait for every slot to end.
stop_slots() { local i=1
  trap '' $sigs
  while [ $i -le $total ]; do kill -TERM %$i 2>/dev/null; i=$((i + 1)); done
  wait_slots; }
# wait_slots: wait for each slot by its pid. Never a bare wait: run from a handler that broke into a wait for a slot
# that has since died, bash 5.3.9's bare wait repeats "pid N is not a child of this shell" forever. A wait on a slot
# already waited for returns 127 at once, and only a child of run.sh, which is a slot, can hold one of these pids.
wait_slots() { local i=1
  while [ $i -le $k ]; do [ -z "${pids[i]:-}" ] || wait "${pids[i]}" 2>/dev/null; i=$((i + 1)); done; }
on_signal() {
  stop_slots
  show_rest
  safe_rm "$root" "$base" || keep_root
  exit $((128 + $1))
}
# Each name is trapped on its own, once kill -l knows it, so a name one platform lacks sets no trap. sigpairs keeps
# name=number for the slots' traps, so a slot sets them without a fork.
known= sigpairs=
for s in $sigs; do
  n=$(kill -l "$s" 2>/dev/null) || continue
  known="$known $s" sigpairs="$sigpairs $s=$n"; trap "on_signal $n" "$s"
done
sigs=${known# }
# The anchor, one per file, started by its slot as a job under set -m, as run_gate in bin/orca-lc starts the gate.
# set -m gives it its own process group: its pid is the group id, and $$ in the test file too. Every case subshell,
# $(...) and child of the file is in that group unless it moves itself out (#354). It also starts the anchor with INT
# and QUIT at their default, since the slot traps them. stdin is /dev/null, so a file in a background group never
# stops on a terminal read.
#
# Its first line binds its four arguments to readonly names no test uses, so a test's top-level set -- or an
# assignment cannot move the marker it writes after the test; an assignment to one stops the test at that line.
# Then:
# 1. it checks it leads its own group: a group with its pid as id exists only if it made it. Otherwise its KILL of
#    group 0 could reach run.sh's caller, so the file is not run.
# 2. it traps each signal with kill -KILL 0, its own group. Caught, not ignored: the test's subshell gets the
#    default dispositions back.
# 3. it runs the test as the right side of a foreground pipeline (a pipeline element is not a background command,
#    so on bash 3.2 too INT and QUIT stay at their default for the test). The watcher on the left sets the same
#    traps, then writes "ready" on the pipeline's own pipe, and the test starts only once it has read it. A watcher
#    that ends first closes the pipe's only write end, so the read gets EOF and the test is not run. Then the
#    watcher fills the pipe until its write blocks; when the test side exits, the pipe's only read end goes, the
#    write fails and PIPE's trap KILLs the group (or, with PIPE ignored on entry, the kill -KILL 0 after the loop
#    does). A signal interrupts the watcher's loop at once, so an INT the test catches or ignores still KILLs the
#    group. Only the watcher writes the pipe and only the test side reads it: the test's stdin is /dev/null, its
#    stdout and stderr are its slot's (fds 3 and 4), and it gets neither fd 3 nor fd 4. The pipeline's stderr is
#    /dev/null, so no Killed or Terminated job-status line reaches the output. The test's subshell traps EXIT with
#    the no-op ":". It is not a cleanup: it stops bash's exec of the last command. Without a trap, bash 5.2.15 execs
#    a test file's last command in place of the subshell when that line is "a; <external command>", so the marker
#    line after the source never runs and the file fails. With an EXIT trap set, bash cannot exec there.
# 4. its last act is kill -KILL 0: whatever the file left in its group ends with it. run.sh owns every temp dir, so
#    a test has nothing of its own to clean up and there is nothing to wait for.
IFS= read -r -d '' anchor <<'ANCHOR' || :
readonly _anchor_lib=$1 _anchor_file=$2 _anchor_ok=$3 _anchor_sigs=$4
kill -0 -- -$$ 2>/dev/null || { echo "run.sh: $_anchor_file got no process group of its own; not run" >&2; exit 1; }
for _s in $_anchor_sigs; do trap 'kill -KILL 0' "$_s"; done
{ { for _s in $_anchor_sigs; do trap 'kill -KILL 0' "$_s"; done
    echo ready
    while printf '%0511d\n' 0; do :; done
    kill -KILL 0
  } | {
    read -r _ || { echo "run.sh: $_anchor_file: its watcher ended before the test started; not run" >&4; exit 1; }
    ( trap : EXIT; . "$_anchor_lib"; cd "$TMPDIR" || exit 1; . "$_anchor_file"; cases_done; [ "$fails" = 0 ] && : > "$_anchor_ok" ) </dev/null >&3 2>&4 3>&- 4>&-
    exit
  }
} 3>&1 4>&2 2>/dev/null
kill -KILL 0
ANCHOR
# Output. Each file named, skipped or not, is entry k of the output, in the order named; a counted file is also file n,
# whose dir is $root/n. Entry k is finished once $root/o<k>.done exists; o<k>.bad marks a counted failure, and
# o<k>.keep a dir safe_rm refused or one that could not be marked. A slot started when every entry before it is
# printed writes straight to run.sh's output, so a lone file, or every file at ORCA_TEST_JOBS=1, prints as it runs;
# any other writes to $root/o<k>.log, printed whole once the entries before it are. Bash 3.2 has no wait -n, so the
# throttle waits for the oldest running slot.
total=0 bad=0 skipped=0 k=0 shown=0 run=0 old='' keep='' pids=()
files=("$@"); [ ${#files[@]} -gt 0 ] || files=("$here"/*.test.sh)
# run_file <n> <real path>: file n's run, in its slot. Returns 1 when the file failed, 2 when its dir could not be
# marked or safe_rm refused it. The file is passed by its real path, since the anchor sources it from its temp dir.
# wait names the job, never a bare wait: a job reaped before a bare wait stays in the job table with its old group
# id, and a later kill %% would go there. Its stderr is dropped on wait itself, a builtin, so no job-status line about
# the anchor shows.
run_file() {
  # Runs from a temp dir that holds only the run's marker, so a test that forgets to cd never touches this checkout.
  mkdir "$root/$1"
  printf '%s\n' "$ORCA_TEST_TOKEN" > "$root/$1/.orca-test-dir" || return 2
  set -m
  ORCA_TEST_TMP="$root/$1" "$BASH" -c "$anchor" _ "$here/lib.sh" "$2" "$root/$1.ok" "$sigs" </dev/null &
  set +m
  wait %% 2>/dev/null
  safe_rm "$root/$1" || return 2
  [ -e "$root/$1.ok" ] || { echo "  FAIL: failed asserts, or exited before its end"; return 1; }
}
# slot <k> <n> <real path>: entry k's slot. Its traps first, then the file, then its markers, .done last.
slot() { local p
  for p in $sigpairs; do trap "slot_signal ${p#*=}" "${p%=*}"; done
  run_file "$2" "$3"
  case $? in 1) : > "$root/o$1.bad";; 2) : > "$root/o$1.keep";; esac
  : > "$root/o$1.done"; }
slot_signal() {
  trap '' $sigs
  kill -KILL %% 2>/dev/null; wait %% 2>/dev/null
  kill -n "$1" $$ 2>/dev/null
  exit $((128 + $1))
}
# start <n> <file> <real path>: file n's header, then its slot, as the next entry.
start() {
  k=$((k + 1))
  if [ "$shown" = $((k - 1)) ]; then
    echo "== $(basename "$2")"
    ( slot "$k" "$1" "$3" ) &
  else
    echo "== $(basename "$2")" > "$root/o$k.log"
    ( slot "$k" "$1" "$3" ) >> "$root/o$k.log" 2>&1 &
  fi
  pids[k]=$!; }
# note <bad|ok> <line>…: the next entry, one that runs no slot, with its lines.
note() { k=$((k + 1))
  printf '%s\n' "${@:2}" > "$root/o$k.log"
  [ "$1" != bad ] || : > "$root/o$k.bad"
  : > "$root/o$k.done"; }
# flush: print every finished entry, whole, from the oldest unprinted one up to the first still running.
flush() {
  while [ "$shown" -lt "$k" ] && [ -e "$root/o$((shown + 1)).done" ]; do
    shown=$((shown + 1))
    [ ! -f "$root/o$shown.log" ] || cat "$root/o$shown.log"
    [ ! -e "$root/o$shown.bad" ] || bad=$((bad + 1))
    [ ! -e "$root/o$shown.keep" ] || keep=1
  done; }
# show_rest: on a stop, print what every unprinted entry has buffered.
show_rest() {
  while [ "$shown" -lt "$k" ]; do
    shown=$((shown + 1)); [ ! -f "$root/o$shown.log" ] || cat "$root/o$shown.log"
  done; }
# scan: one walk over the unprinted entries; sets run to how many have no .done marker and old to the first of them
# (empty when none).
scan() { local i=$((shown + 1)); run=0 old=''
  while [ "$i" -le "$k" ]; do
    [ -e "$root/o$i.done" ] || { run=$((run + 1)); [ -n "$old" ] || old=$i; }; i=$((i + 1))
  done; }
# wait_oldest: block until the oldest running slot the last scan found ends. A slot killed before its .done marker
# gets one, failing, so the runner never waits on it forever, and its output says why.
wait_oldest() { [ -n "$old" ] || return 0
  wait "${pids[old]}" 2>/dev/null
  [ -e "$root/o$old.done" ] || {
    echo "  FAIL: file job ended without a status" >> "$root/o$old.log"
    : > "$root/o$old.bad"; : > "$root/o$old.done"; }; }
for f in "${files[@]}"; do
  flush; [ -z "$keep" ] || break
  if [ ! -f "$f" ]; then total=$((total+1)); note bad "== $(basename "$f")" "  FAIL: no such file: $f"; continue; fi
  # Only a test is sourced (#347): handed run.sh itself, as test-affected did, run.sh ran again on the same
  # arguments until fork failed. Its name and its real path's name must both end in .test.sh, so a x.test.sh
  # link to a harness file is skipped too. A skipped file is not counted and fails nothing. A file whose real path
  # cannot be read is a counted FAIL, so a run without a working realpath fails instead of skipping every file.
  rp=$(realpath "$f") || { total=$((total+1)); note bad "== $(basename "$f")" "  FAIL: realpath failed"; continue; }
  case $f in *.test.sh) ;; *) rp=;; esac
  case $rp in *.test.sh) ;; *) note ok "SKIP: $f is not a test file"; skipped=$((skipped+1)); continue;; esac
  total=$((total+1))
  if ! err=$(bash -n "$f" 2>&1); then note bad "== $(basename "$f")" ${err:+"$err"} "  FAIL: syntax error"; continue; fi
  scan
  while [ -z "$keep" ] && [ "$run" -ge "$ORCA_TEST_JOBS" ]; do wait_oldest; flush; scan; done
  [ -z "$keep" ] || break
  start "$total" "$f" "$rp"
done
while [ -z "$keep" ] && [ "$shown" -lt "$k" ]; do scan; wait_oldest; flush; done
# A refused or unmarked dir: stop the slots still running, print what they left, keep the root.
[ -z "$keep" ] || { stop_slots; show_rest; keep_root; }
# Every slot wrote its .done as its last act; this wait sees them gone before the root goes.
wait_slots
if [ $skipped -gt 0 ]; then echo "$((total-bad))/$total test files passed, $skipped skipped"
else echo "$((total-bad))/$total test files passed"; fi
safe_rm "$root" "$base" || keep_root
# At least one file was given, counted or skipped: a bare run.sh that finds no test file fails on the literal glob.
[ ${#files[@]} -gt 0 ] && [ $bad = 0 ]
