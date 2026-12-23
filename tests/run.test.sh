# tests/run.sh and lib.sh's case runner (#340): files and cases run in parallel, print whole and in order, and
# every failure reaches the summary and the exit status. Each check runs the real run.sh as a child on small fake
# test files in a temp dir; run.sh loads lib.sh into each of them as it does for any test file. Each check writes
# its own markers, under names no other check uses, into one temp dir made for this run, so nothing is deleted.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }

temp_dir ft
temp_dir RT; export RT
# rt <jobs> <file…>: run.sh on the named fake files; sets out (stdout and stderr) and st.
rt() { local j=$1; shift; out=$(cd "$ft" && ORCA_TEST_JOBS=$j "$ORCA_SRC/tests/run.sh" "$@" 2>&1); st=$?; }
# wait_for <file>: up to 10 s for a marker another job writes. The fake files run in a child run.sh and cannot
# see this file's functions, so the helper is written once to $RT/wait_for.sh and each fake file sources it.
cat > "$RT/wait_for.sh" <<'EOF'
wait_for() { local i=0; while [ ! -e "$1" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done; [ -e "$1" ]; }
EOF

# A slow file named first still prints first, ahead of a fast second one that finished before it; no interleaving.
cat > "$ft/slow.test.sh" <<'EOF'
. "$RT/wait_for.sh"; echo slow-1
wait_for "$RT/fast.done" && echo "slow-2 saw fast end"
EOF
printf 'echo fast-1; echo fast-2; : > "$RT/fast.done"\n' > "$ft/fast.test.sh"
rt 2 slow.test.sh fast.test.sh
assert_status "$st" 0 "ordering: $out"
assert_eq "$out" "$(printf '%s\n' '== slow.test.sh' slow-1 'slow-2 saw fast end' '== fast.test.sh' fast-1 fast-2 '2/2 test files passed')" "ordering: files print whole, in the order named"

# A file whose run_case job records a failure fails, and the run exits non-zero.
printf 'f() { fail boom; }\nrun_case "-- f" f\n' > "$ft/bad.test.sh"
printf 'echo fine\n' > "$ft/good.test.sh"
rt 2 bad.test.sh good.test.sh
assert_status "$st" 1 "case failure: exit 1"
assert_contains "$out" "1/2 test files passed"
assert_contains "$out" "FAIL: boom"

# Inside one file: three jobs (slow, fast, fast) print in start order with their labels; fails is their sum.
cat > "$ft/three.test.sh" <<'EOF'
c() { local i=0; sleep "$1"; echo "body $2"; while [ $i -lt "$3" ]; do fail "$2-$i"; i=$((i + 1)); done; }
run_case "-- s" c 1 s 1; run_case "-- f1" c 0 f1 2; run_case "-- f2" c 0 f2 0
cases_done; echo "fails=$fails"; fails=0
EOF
rt 3 three.test.sh
assert_status "$st" 0 "three cases: $out"
assert_eq "$(grep -E '^(-- |body |fails=)' <<<"$out")" "$(printf '%s\n' '-- s' 'body s' '-- f1' 'body f1' '-- f2' 'body f2' 'fails=3')" "three cases: order and failure sum"

# Inside one file, cases run in parallel: an earlier case blocks on a fifo until a later case writes a mark into
# it. Run one at a time (or with lib.sh falling back to one job), the runner stops for w through wait, which here
# closes the fifo's last write end first, so w reads EOF, fails and ends: no hang, and no timer.
cat > "$ft/par.test.sh" <<'EOF'
mkfifo "$RT/par.fifo"
# The runner stops for a job only through wait (Q7: no polling). Closing fd 8 first makes that stop release w.
wait() { exec 8>&-; builtin wait "$@"; }
w() { local l=; read -r l < "$RT/par.fifo"; if [ "$l" = mark ]; then echo "w saw mark"; else fail "w: m had not started while w ran"; fi; }
m() { if { echo mark >&8; } 2>/dev/null; then echo "m wrote mark"; else echo "m: no writer"; fi; }
run_case "-- w" w
exec 8>"$RT/par.fifo"   # returns once w has opened the read end
run_case "-- m" m
EOF
rt 2 par.test.sh
assert_status "$st" 0 "cases in parallel: $out"
assert_eq "$out" "$(printf '%s\n' '== par.test.sh' '-- w' 'w saw mark' '-- m' 'm wrote mark' '1/1 test files passed')" "cases in parallel: the earlier case saw the later one's mark"

# ORCA_TEST_JOBS=1: cases, and files, run one after another (start and end marks never overlap).
cat > "$ft/seq.test.sh" <<'EOF'
c() { echo "start $1" >> "$RT/seq"; sleep 0.2; echo "end $1" >> "$RT/seq"; }
run_case "-- a" c a; run_case "-- b" c b; run_case "-- c" c c
EOF
rt 1 seq.test.sh
assert_status "$st" 0 "jobs=1 cases: $out"
assert_eq "$(cat "$RT/seq")" "$(printf '%s\n' 'start a' 'end a' 'start b' 'end b' 'start c' 'end c')" "jobs=1: cases one at a time"
printf 'echo "start x" >> "$RT/fseq"; sleep 0.3; echo "end x" >> "$RT/fseq"\n' > "$ft/x.test.sh"
printf 'echo "start y" >> "$RT/fseq"; sleep 0.3; echo "end y" >> "$RT/fseq"\n' > "$ft/y.test.sh"
rt 1 x.test.sh y.test.sh
assert_status "$st" 0 "jobs=1 files: $out"
assert_eq "$(cat "$RT/fseq")" "$(printf '%s\n' 'start x' 'end x' 'start y' 'end y')" "jobs=1: files one at a time"

# An invalid ORCA_TEST_JOBS stops run.sh before any file runs.
printf ': > "$RT/ran"\n' > "$ft/mark.test.sh"
for v in 0 abc; do
  rt "$v" mark.test.sh
  assert_status "$st" 1 "ORCA_TEST_JOBS=$v: exit 1"
  assert_eq "$out" "run.sh: ORCA_TEST_JOBS must be a positive integer, got '$v'" "ORCA_TEST_JOBS=$v: the message only"
  [ ! -e "$RT/ran" ] || fail "ORCA_TEST_JOBS=$v: a file ran"
done

# A file that starts cases and never calls cases_done still has their failures counted (run.sh calls it).
printf 'f() { sleep 0.5; fail late; }\nrun_case "-- late" f\n' > "$ft/nodone.test.sh"
rt 2 nodone.test.sh
assert_status "$st" 1 "no cases_done: exit 1"
assert_contains "$out" "FAIL: late"
assert_contains "$out" "0/1 test files passed"

# A case that sets its own EXIT trap and exits 3 early counts 3; run_case returns 0 even for a failing job.
cat > "$ft/early.test.sh" <<'EOF'
e() { trap 'echo trapped' EXIT; exit 3; fail never; }
run_case "-- e" e && echo ok || echo bad
cases_done; echo "fails=$fails"; fails=0
EOF
rt 2 early.test.sh
assert_status "$st" 0 "early exit: $out"
assert_eq "$out" "$(printf '%s\n' '== early.test.sh' ok '-- e' trapped 'fails=3' '1/1 test files passed')" "early exit: counts 3, run_case returned 0"
