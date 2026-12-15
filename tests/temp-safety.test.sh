# Temp-dir safety (#347): a lost or bad temp dir stops the test file before anything runs against it, a TERM, HUP
# or INT to tests/run.sh stops the running file before its temp root goes, a group run.sh cannot stop keeps the
# root, run.sh runs only *.test.sh files, no HOME is ever deleted, and every harness delete goes through safe_rm,
# which removes only a dir under the run's root that holds the run's marker. The cases reproduce the incident's empty-$d path, so they are contained: each fixture
# runs through a nested run.sh with a recording rm first on its PATH, and its body runs with a PATH of recording
# stubs alone (rm mkdir git cp ln chmod mv, plus the case's own), with wrap and stub redefined to record; a body that
# needs a real tool says so and keeps the recording rm first. A regression reaches no real rm and no path outside
# this file's TMPDIR, as root too, so there is no root skip.

real_mktemp=$(command -v mktemp) real_sleep=$(command -v sleep)

# mkstub <file> <body>: a /bin/sh script running <body>.
mkstub() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }

# kit <case>: k=$TMPDIR/<case> with a log, stubs/ (a recording rm mkdir git cp ln chmod mv each) and rmonly/ (the
# recording rm alone). A recording tool appends its name, then one "<name><TAB><arg>" line per argument, to the log
# and changes nothing else; the log path is baked in and the script uses builtins only.
kit() { local t b
  k=$TMPDIR/$1; mkdir "$k" "$k/stubs" "$k/rmonly"; : > "$k/log"
  for t in rm mkdir git cp ln chmod mv; do
    b="echo $t >> '$k/log'; for a in \"\$@\"; do printf '$t\\t%s\\n' \"\$a\" >> '$k/log'; done"
    mkstub "$k/stubs/$t" "$b"; [ $t != rm ] || mkstub "$k/rmonly/rm" "$b"
  done; }

# fixture [setup] <body>: $k/f.test.sh. After lib.sh (run.sh sources it) it sources install-lib.sh, whose links_ok
# probe runs on the real tools and a sound TMPDIR, sets k to this case's kit, redefines wrap and stub to record (the
# real ones write "$d/bin/<tool>" through a redirect no PATH stub intercepts), sets links_ok=1 for link mode, runs
# [setup], and sets PATH to $k/stubs alone before <body>.
fixture() {
  { echo '. "$ORCA_SRC/tests/install-lib.sh"'
    echo "k='$k'"
    echo "wrap() { printf 'wrap\\t%s\\n' \"\$d/bin/\$1\" >> '$k/log'; }"
    echo "stub() { printf 'stub\\t%s\\n' \"\$d/bin/\$1\" >> '$k/log'; }"
    echo "links_ok=1; t_mark() { : > '$k/mark'; }"
    echo "$1"
    echo "PATH='$k/stubs'"
    echo "$2"; } > "$k/f.test.sh"; }

# nest [file…]: run the files (default $k/f.test.sh) through a nested tests/run.sh with $k/rmonly first on its PATH;
# sets st, and out from $k/out (a file, not a $(...), so a stray fixture cannot hold this file open). Refuses
# without the recording rm.
nest() {
  [ -x "$k/rmonly/rm" ] && [ -x "$k/stubs/rm" ] || { fail "$k: no recording rm, nested run.sh not started"; return 1; }
  [ $# -gt 0 ] || set -- "$k/f.test.sh"
  PATH="$k/rmonly:$PATH" "$ORCA_SRC/tests/run.sh" "$@" > "$k/out" 2>&1; st=$?; out=$(cat "$k/out"); }

# outside: each argument in $k/log, not an option, that does not lie under this file's TMPDIR. Case 13's
# "kill<TAB>live" and "kill<TAB>gone" lines are not arguments.
outside() { awk -F'\t' -v t="$TMPDIR/" 'NF > 1 && $2 !~ /^-/ && index($2, t) != 1 &&
  !($1 == "kill" && $2 ~ /^(live|gone)$/)' "$k/log"; }
clean_log() { local o; o=$(outside); [ -z "$o" ] || fail "$1: a stub got a path outside this file's TMPDIR:
$o"; }

# kill_child <pid> <group>: KILL a fixture's recorded child <pid> only while ps shows it still in <group>, the
# fixture's shell pid. Once run.sh has exited, a live recorded pid may be a process that took the number after the
# fixture's was reaped, so a pid whose group cannot be read (Git Bash has no ps -o) or is another gets no signal.
kill_child() { local g
  [ -n "$1" ] && [ -n "$2" ] || return 0
  g=$(ps -o pgid= -p "$1" 2>/dev/null | tr -d ' ')
  if [ "$g" = "$2" ]; then kill -KILL "$1" 2>/dev/null; fi; }

# stopped <label> <reason>: the case's marker is absent, temp_dir's stop line carries <reason>, the nested run.sh
# failed the file, and the stubs saw only this TMPDIR.
stopped() {
  [ ! -e "$k/mark" ] || fail "$1: the case ran past the bad temp dir"
  assert_contains "$out" "  FAIL: temp_dir: mktemp -d gave '" "$1: no temp_dir stop line in: $out"
  assert_contains "$out" "$2" "$1: the stop line does not carry $2"
  assert_contains "$out" "; stopping this test file" "$1: the stop line does not say the file stops"
  assert_contains "$out" "0/1 test files passed" "$1: the nested run.sh did not fail the file"
  clean_log "$1"; }

# stops <label> <reason>: as stopped, for any stop line: the marker is absent, the output carries "  FAIL: <reason>;
# stopping this test file", the nested run.sh failed the file, and the stubs saw only this TMPDIR.
stops() {
  [ ! -e "$k/mark" ] || fail "$1: the case ran past the stop"
  assert_contains "$out" "  FAIL: $2; stopping this test file" "$1: no stop line '$2' in: $out"
  assert_contains "$out" "0/1 test files passed" "$1: the nested run.sh did not fail the file"
  clean_log "$1"; }

# section <file> <label>: the lines of <file> after the line "== <label>", up to the next "== " line. A fixture
# writes those lines, with echo, around each step it wants told apart in the log or its results.
section() { awk -v l="== $2" '$0 == l { on = 1; next } /^== / { on = 0 } on' "$1"; }

# Cases 1-4: sandbox with a lost TMPDIR (mktemp fails as in the incident), and with mktemp giving nothing, a regular
# file, or a directory outside the file's root. Each stops the file before the case runs.
kit c1; mkstub "$k/stubs/mktemp" "exec '$real_mktemp' \"\$@\""
fixture 'export TMPDIR="$TMPDIR/gone"' 'one t_mark link'; nest
stopped "sandbox, TMPDIR gone" "gave ''"

kit c2; mkstub "$k/stubs/mktemp" 'exit 0'
fixture '' 'one t_mark link'; nest
stopped "sandbox, mktemp printed nothing" "gave '' (status 0)"

kit c3; mkstub "$k/stubs/mktemp" 'echo "$TMPDIR/afile"'
fixture ': > "$TMPDIR/afile"' 'one t_mark link'; nest
stopped "sandbox, mktemp gave a file" "/afile' (status 0)"

kit c4; mkdir "$k/outside"; mkstub "$k/stubs/mktemp" "echo '$k/outside'"
fixture '' 'one t_mark link'; nest
stopped "sandbox, mktemp gave a dir outside the root" "gave '$k/outside' (status 0)"

# Case 5: the stop reaches past $(new_repo), so the line after it never runs. mktemp gives a directory inside this
# TMPDIR but outside the fixture's root, never an empty one: that would point new_repo's redirects at /repo.
kit c5; mkdir "$k/outside"; mkstub "$k/stubs/mktemp" "echo '$k/outside'"
fixture '' "r=\$(new_repo); : > '$k/mark'"; nest
stopped "\$(new_repo), mktemp gave a dir outside the root" "gave '$k/outside' (status 0)"

# Case 6: a TERM, HUP or INT to run.sh's pid alone, as a tool killing the command sends, ends the running file's shell
# and the child it waits on before run.sh exits 128+signal. run.sh starts under set -m: a background job started
# without it ignores INT, and bash cannot trap a signal ignored on entry. A recorded pid still alive fails the case;
# the child is KILLed only through kill_child, and the shell's pid gets no signal.
for sig in TERM HUP INT; do
  case $sig in TERM) want=143;; HUP) want=129;; INT) want=130;; esac
  kit "c6-$sig"; mkstub "$k/stubs/sleep" "exec '$real_sleep' \"\$@\""
  fixture '' "echo \$\$ > '$k/shell'; sleep 47 & echo \$! > '$k/child'; wait; : > '$k/mark'"
  [ -x "$k/rmonly/rm" ] || { fail "$sig: no recording rm, nested run.sh not started"; continue; }
  set -m; PATH="$k/rmonly:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1 & rpid=$!; set +m
  n=0; until [ -s "$k/child" ] || [ $n = 100 ]; do sleep 0.1; n=$((n + 1)); done
  kill -s "$sig" "$rpid" 2>/dev/null
  n=0; while kill -0 "$rpid" 2>/dev/null && [ $n -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
  if kill -0 "$rpid" 2>/dev/null; then fail "$sig: run.sh still running 20s after the signal"; kill -KILL -- "-$rpid" 2>/dev/null; fi
  wait "$rpid" 2>/dev/null; st=$?
  assert_status "$st" "$want" "$sig: run.sh exited $st, expected $want"
  P=$(cat "$k/shell" 2>/dev/null)
  for p in shell child; do q=$(cat "$k/$p" 2>/dev/null)
    if [ -z "$q" ]; then fail "$sig: the fixture never wrote its $p pid"
    elif kill -0 "$q" 2>/dev/null; then fail "$sig: the fixture's $p ($q) outlived run.sh"
      if [ $p = child ]; then kill_child "$q" "$P"; fi
    fi
  done
  [ ! -e "$k/mark" ] || fail "$sig: the fixture ran past its wait"
  clean_log "$sig"
done

# Case 7: every temp dir goes through temp_dir, no rm names a whole HOME, and every harness delete goes through
# safe_rm. In tests/*.sh but this file, which names the patterns: "$(mktemp" stands only in lib.sh's temp_dir and
# run.sh's root; no rm command has a whole HOME as an argument; and in run.sh, lib.sh, install-lib.sh and
# safe-rm.sh, an rm command with a $ in its arguments stands only in safe_rm. Comments count.
# where: file:line:function:text for each line, function being the one whose body holds the line, as a "name() {"
# line and a "}" at column 0, or a body closed on its own line, tell.
where() { awk '
    FNR == 1 { fn = "" }
    /^[A-Za-z_][A-Za-z0-9_]*\(\) *\{/ { fn = $0; sub(/\(.*/, "", fn) }
    { n = split(FILENAME, p, "/"); print p[n] ":" FNR ":" fn ":" $0 }
    /^\}/ || /^[A-Za-z_][A-Za-z0-9_]*\(\) *\{.*\}[[:space:]]*$/ { fn = "" }' "$ORCA_SRC"/tests/*.sh |
  grep -v '^temp-safety\.test\.sh:'; }
# hits <string>: where's lines whose text holds <string>.
hits() { where | awk -v s="$1" '{ t = $0; sub(/^[^:]*:[^:]*:[^:]*:/, "", t) } index(t, s)'; }
bad=$(hits '$(mktemp' | grep -vE '^lib\.sh:[0-9]+:temp_dir:|^run\.sh:[0-9]+::root=\$\(mktemp -d\)$')
[ -z "$bad" ] || fail "\$(mktemp outside temp_dir; use temp_dir <var> from lib.sh:
$bad"
# flagged <matcher> [<file ERE>]: where's lines, of the files whose name matches <file ERE> when given, whose text
# <matcher> flags. A matcher reads lines on stdin and prints the ones it flags, judging each line alone, so a text
# it flags once is flagged wherever it stands.
flagged() {
  where | grep -E "^(${2:-[^:]+}):" > "$TMPDIR/where"
  sed 's/^[^:]*:[^:]*:[^:]*://' "$TMPDIR/where" | "$1" > "$TMPDIR/flagged"
  awk 'FILENAME == ARGV[1] { f[$0]; next } { t = $0; sub(/^[^:]*:[^:]*:[^:]*:/, "", t) } t in f' \
    "$TMPDIR/flagged" "$TMPDIR/where"; }
# samples <matcher> <name> <flag lines> <pass lines>: the matcher, fed both sets, prints exactly the flag lines.
# A matcher that flags nothing, or everything, fails here, before the tree check it would make vacuous.
samples() { local got; got=$(printf '%s\n%s\n' "$3" "$4" | "$1")
  [ "$got" = "$3" ] && return 0
  fail "the $2 matcher is broken; it flagged:
$got
instead of:
$3"; return 1; }
# home_rm: an rm command (the word rm after the line start, whitespace or one of ;&|({`/\'", then whitespace) with an
# argument, in any position and after any flags, that is a whole HOME: $HOME, ${HOME} (or ${HOME:-...}),
# $SANDBOX_HOME, ${SANDBOX_HOME} or ~, quoted or not, alone or followed by any of / . * and quotes ("$HOME"/.*).
read -r home_re <<'EOF'
(^|[[:space:];&|({`/\'"])rm[[:space:]]+([^;&|]*[[:space:]])?["']?(\$(\{(SANDBOX_)?HOME(:?[-?=+][^}]*)?\}|(SANDBOX_)?HOME)|~)["'/.*]*([[:space:];&|)'`]|$)
EOF
home_rm() { grep -E -- "$home_re"; }
# harness_rm: an rm command with a $ in its arguments.
read -r harness_re <<'EOF'
(^|[[:space:];&|({`/\'"])rm[[:space:]]+[^;&|]*\$
EOF
harness_rm() { grep -E -- "$harness_re"; }
if samples home_rm HOME "$(cat <<'EOF'
rm -rf "$HOME"
rm -rf $HOME
rm -rf "${HOME}"
rm -r "$HOME/"
rm -rf "$HOME"/*
rm -rf "$HOME/"*
rm -rf "$HOME"/.*
rm -fr -- "$SANDBOX_HOME/."
rm -rf "$d/cfg" "$HOME"
x=1; rm -rf "$HOME"
/bin/rm -rf "$HOME"
trap 'rm -rf "$HOME"' EXIT
rm -rf "${HOME:?}"/
rm -rf ~
EOF
)" "$(cat <<'EOF'
rm "$HOME/.claude.json"
rm -rf "$HOME/.claude/skills"
rm -rf "$HOMEDIR"
confirm "$HOME"
mkdir -p "$HOME"
rm -rf ~/.claude
EOF
)"; then
  bad=$(flagged home_rm)
  [ -z "$bad" ] || fail "an rm of a whole HOME; reset_home in install-lib.sh gives a case a new HOME instead:
$bad"
fi
if samples harness_rm harness "$(cat <<'EOF'
rm -rf "$root"
trap 'rm -rf "$d"' EXIT
rm -f "$x/y"
rm "$_p"
EOF
)" "$(cat <<'EOF'
safe_rm "$d"
# rm -rf the dir
EOF
)"; then
  bad=$(flagged harness_rm '(run|lib|install-lib|safe-rm)\.sh' | grep -vE '^safe-rm\.sh:[0-9]+:safe_rm:')
  [ -z "$bad" ] || fail "a harness rm of a variable path outside safe_rm; delete through safe_rm from safe-rm.sh:
$bad"
fi

# Case 8: run.sh runs only *.test.sh files. test-affected once handed it run.sh itself, which sourced as a test ran
# run.sh again on the same arguments until fork failed. A plain file and a *.test.sh link to it (where symlinks
# work) are refused unsourced: each writes the marker if sourced. A passing f.test.sh still runs. None of the inputs
# is run.sh, so a regression cannot recurse.
kit c8; fixture '' ':'
echo ": > '$k/mark'" > "$k/plain.sh"; refused=("$k/plain.sh")
ln -s "$k/plain.sh" "$k/lnk" 2>/dev/null && [ -L "$k/lnk" ] && mv "$k/lnk" "$k/link.test.sh" && refused+=("$k/link.test.sh")
nest "${refused[@]}" "$k/f.test.sh"
assert_status "$st" 1 "not a test file: run.sh exited $st, expected 1"
for f in "${refused[@]}"; do assert_contains "$out" "  FAIL: not a test file: $f" "not a test file: $f was not refused"; done
[ ! -e "$k/mark" ] || fail "not a test file: a refused file was sourced"
assert_contains "$out" "1/$((${#refused[@]} + 1)) test files passed" "not a test file: f.test.sh did not pass alone"
clean_log "not a test file"

# Case 9: safe_rm deletes a dir strictly under the root that holds the run's marker, and refuses every other path
# before any rm. The fixture builds its own root, token and fake real HOME (two levels inside the root) with the
# real tools, then calls safe_rm with the stubs alone. Each call's output and status go to $k/res, and its stub
# records to $k/log, each after a "== <label>" line. Where symlinks are missing, the two symlink calls are skipped.
kit c9
fixture "$(cat <<'EOF'
R=$TMPDIR/w/root; mkdir -p "$R/a/home" "$R/good" "$R/good2" "$R/unmarked" "$R/other" "$R/lnmark" "$TMPDIR/w/out"
ORCA_TEST_ROOT=$R ORCA_TEST_TOKEN=c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9c9 ORCA_TEST_REAL_HOME=$R/a/home
for x in "$R" "$R/a" "$R/a/home" "$R/good" "$R/good2" "$TMPDIR/w/out"; do
  printf '%s\n' "$ORCA_TEST_TOKEN" > "$x/.orca-test-dir"; done
printf '%s\n' 0123456789abcdef0123456789abcdef > "$R/other/.orca-test-dir"
links=0; ln -s "$R/good/.orca-test-dir" "$R/lnmark/.orca-test-dir" 2>/dev/null && [ -L "$R/lnmark/.orca-test-dir" ] &&
  ln -s "$R/good2" "$R/lndir" 2>/dev/null && [ -L "$R/lndir" ] && links=1
printf '%s\n%s\n%s\n' "$R" "$(cd -P "$R" && pwd -P)" "$links" > "$k/paths"
call() { local l=$1; shift; echo "== $l" >> "$k/log"; echo "== $l" >> "$k/res"; "$@" >> "$k/res" 2>&1
  echo "status $?" >> "$k/res"; }
no_token() { ( unset ORCA_TEST_TOKEN; safe_rm "$@" ); }
no_root() { ( unset ORCA_TEST_ROOT; safe_rm "$@" ); }
EOF
)" "$(cat <<'EOF'
call empty safe_rm ''
call notoken no_token "$R/good"
call noroot no_root "$R/good"
call slash safe_rm /
call home safe_rm "$R/a/home"
call parent safe_rm "$R/a"
call outside safe_rm "$TMPDIR/w/out"
call root safe_rm "$R"
call unmarked safe_rm "$R/unmarked"
call other safe_rm "$R/other"
[ "$links" = 0 ] || { call lnmark safe_rm "$R/lnmark"; call lndir safe_rm "$R/lndir"; }
call good safe_rm "$R/good"
call nope safe_rm "$R/nope"
echo "== end" >> "$k/log"
EOF
)"; nest
R='' RR='' links=0; { read -r R; read -r RR; read -r links; } < "$k/paths"
assert_contains "$out" "1/1 test files passed" "safe_rm: the fixture did not run to its end: $out"
# refusal <label> <dir: reason>: the call printed "safe_rm: refused <dir: reason>", returned 1, and ran no tool.
refusal() { local res; res=$(section "$k/res" "$1")
  assert_contains "$res" "safe_rm: refused $2" "safe_rm, $1: no 'safe_rm: refused $2' in: $res"
  assert_eq "${res##*$'\n'}" "status 1" "safe_rm, $1: not refused with status 1: $res"
  assert_eq "$(section "$k/log" "$1")" "" "safe_rm, $1: a tool ran: $(section "$k/log" "$1")"; }
refusal empty ": no path given"
refusal notoken "$R/good: ORCA_TEST_TOKEN is empty"
refusal noroot "$R/good: no base: ORCA_TEST_ROOT is empty"
refusal slash "/: is /"
refusal home "$R/a/home: is the real HOME"
refusal parent "$R/a: holds the real HOME"
refusal outside "${R%/root}/out: is not strictly under"
refusal root "$R: is not strictly under"
refusal unmarked "$R/unmarked: has no .orca-test-dir marker"
refusal other "$R/other: its .orca-test-dir holds another token"
if [ "$links" = 1 ]; then
  refusal lnmark "$R/lnmark: its .orca-test-dir is a symlink"
  refusal lndir "$R/lndir: is a symlink"
fi
assert_eq "$(section "$k/res" good)" "status 0" "safe_rm, good: $(section "$k/res" good)"
assert_eq "$(section "$k/log" good)" "$(printf 'rm\nrm\t-rf\nrm\t--\nrm\t%s' "$RR/good")" \
  "safe_rm, good: not one rm -rf -- of the resolved path: $(section "$k/log" good)"
assert_eq "$(section "$k/res" nope)" "status 0" "safe_rm, a missing path: $(section "$k/res" nope)"
assert_eq "$(section "$k/log" nope)" "" "safe_rm, a missing path: a tool ran: $(section "$k/log" nope)"
clean_log "safe_rm"

# Case 10: reset_home gives the case a new empty HOME and deletes nothing; the old ones stay in $d until one()
# removes $d. The body needs a real mkdir, so it puts the real PATH back behind the recording rm. With d outside the
# file's root, or empty, reset_home stops the file before it makes anything.
kit c10
fixture 'P=$PATH' "$(cat <<'EOF'
PATH=$k/rmonly:$P
echo "== body" >> "$k/log"
temp_dir d; printf '%s\n' "$ORCA_TEST_TOKEN" > "$d/.orca-test-dir"; mkdir "$d/home"; : > "$d/home/keep"
point_home "$d/home"; reset_home; reset_home
echo "== end" >> "$k/log"
assert_eq "$HOME" "$d/home.2" "reset_home: HOME is $HOME, expected $d/home.2"
assert_eq "$SANDBOX_HOME" "$d/home.2" "reset_home: SANDBOX_HOME is $SANDBOX_HOME, expected $d/home.2"
assert_eq "$C" "$d/home.2/.claude" "reset_home: C is $C"
assert_eq "$M" "$d/home.2/.local/state/orca/install.manifest" "reset_home: M is $M"
[ -d "$d/home.2" ] && [ -z "$(ls -A "$d/home.2")" ] || fail "reset_home: $d/home.2 is not an empty dir"
[ -e "$d/home/keep" ] || fail "reset_home: $d/home/keep is gone"
[ -d "$d/home.1" ] || fail "reset_home: $d/home.1 is gone"
: > "$k/mark"
EOF
)"; nest
assert_contains "$out" "1/1 test files passed" "reset_home: the fixture failed: $out"
[ -e "$k/mark" ] || fail "reset_home: the fixture did not run to its end"
assert_eq "$(section "$k/log" body | grep -c '^rm$')" 0 "reset_home deleted: $(section "$k/log" body)"
clean_log "reset_home"

kit c10-out; mkdir "$k/outside"
fixture '' "d='$k/outside'; reset_home; : > '$k/mark'"; nest
stops "reset_home, d outside the root" "reset_home: the sandbox dir is outside this file's root: $k/outside"

kit c10-empty
fixture '' "d=; reset_home; : > '$k/mark'"; nest
stops "reset_home, d empty" "reset_home: no sandbox dir: d=''"

# Case 11: guard refuses a HOME that is the real HOME, a dir above it, a dir outside $d or a symlink in $d to one,
# so install.sh never runs there; HOME=$d/home/ passes. The fake real HOME and the dir above it lie inside $d, so
# each refusal is the HOME check's own. The fixture's install.sh only records its HOME, with builtins, and inst's
# cat passes through to the real one.
kit c11; mkstub "$k/stubs/cat" "exec '$(command -v cat)' \"\$@\""
fixture "$(cat <<'EOF'
temp_dir d; mkdir -p "$d/home" "$d/bin" "$d/src" "$d/up/home" "$TMPDIR/out"
ORCA_TEST_REAL_HOME=$d/up/home SRC=$d/src
printf 'echo "$HOME" >> "%s"\n' "$k/ran" > "$SRC/install.sh"
links=0; ln -s "$TMPDIR/out" "$d/out" 2>/dev/null && [ -L "$d/out" ] && links=1
printf '%s\n%s\n' "$d" "$links" > "$k/paths"
EOF
)" "$(cat <<'EOF'
for h in "$d/up/home" "$d/up" "$TMPDIR/out" "$d/home/"; do ( HOME=$h inst ); done
[ "$links" = 0 ] || ( HOME=$d/out inst )
EOF
)"; nest
d='' links=0; { read -r d; read -r links; } < "$k/paths"
for r in "the real HOME: $d/up/home" "above the real HOME: $d/up" "outside the sandbox: ${d%/*}/out"; do
  assert_contains "$out" "  FAIL: guard: HOME is $r" "guard: no 'FAIL: guard: HOME is $r' in: $out"
done
[ "$links" = 0 ] || assert_contains "$out" "  FAIL: guard: HOME is outside the sandbox: $d/out" \
  "guard: no 'FAIL: guard: HOME is outside the sandbox: $d/out' in: $out"
assert_eq "$(cat "$k/ran" 2>/dev/null)" "$d/home/" "guard: install.sh ran with HOME: $(cat "$k/ran" 2>/dev/null)"
clean_log "guard"

# Case 12: run.sh marks its root and each file's dir with the run's token, and when a file's dir holds another token
# at cleanup, safe_rm refuses it and run.sh keeps its root and exits 1: no rm names the root or anything in it.
kit c12
fixture '' "$(cat <<'EOF'
printf '%s\n%s\n' "${ORCA_TEST_ROOT:-}" "$ORCA_TEST_TMP" > "$k/paths"
a='' b=''; read -r a < "${ORCA_TEST_ROOT:-}/.orca-test-dir"; read -r b < "$ORCA_TEST_TMP/.orca-test-dir"
[ -n "${ORCA_TEST_TOKEN:-}" ] && [ "$a" = "$ORCA_TEST_TOKEN" ] && [ "$b" = "$ORCA_TEST_TOKEN" ] ||
  fail "markers: the root's holds '$a', the file dir's '$b', the token is '${ORCA_TEST_TOKEN:-}'"
printf '%s\n' 0123456789abcdef0123456789abcdef > "$ORCA_TEST_TMP/.orca-test-dir"
EOF
)"; nest
R='' T=''; { read -r R; read -r T; } < "$k/paths"
assert_status "$st" 1 "run.sh refusal: exited $st, expected 1"
assert_not_contains "$out" "FAIL: markers" "run.sh refusal: the markers do not hold the token: $out"
assert_contains "$out" "safe_rm: refused $T: " "run.sh refusal: no 'safe_rm: refused $T: ' in: $out"
assert_contains "$out" "run.sh: kept $R" "run.sh refusal: no 'run.sh: kept $R' in: $out"
gone=$(awk -F'\t' -v r="$R" '$1 == "rm" && index($2, r) == 1' "$k/log")
[ -n "$R" ] && [ -z "$gone" ] || fail "run.sh refusal: an rm named the root or a dir in it ('$R'): $gone"
clean_log "run.sh refusal"

# Case 13: a file's group still there 10s after run.sh's KILL is stuck, so run.sh gives up on it, keeps its root and
# exits 1. No process can be made to outlive a KILL portably, so run.sh inherits a kill function that fakes only
# kill -0, and the group never looks gone. Every other call is logged (kill, one "kill<TAB><arg>" line per argument,
# then "kill<TAB>live" or "kill<TAB>gone": whether builtin kill -0 found its last argument alive just before it is
# forwarded; builtins only) and goes to the builtin with the same arguments. The function is defined only in the
# subshell that execs run.sh, so this file's kill stays the builtin. The fake kill -0 alone makes run.sh's leftover
# check run stop_running. The fixture starts its child with TERM ignored (trap '' TERM before it, trap - TERM after;
# an ignored signal stays ignored across fork and exec, and a ( trap '' TERM; exec … ) subshell would leave a moment
# before its trap in which the TERM could end it). So run.sh's TERM and KILL both reach the fixture's group while it
# is alive: the child keeps the group alive for the KILL, and its pid serves the check that nothing is left. A sleep
# stub on run.sh's PATH, after the recording rm, cuts its 0.1s polls to 0.01s; the 60s bound does not rely on it. On
# overrun the case fails and KILLs run.sh's group. A recorded pid still alive 5s after run.sh fails the case; the
# child is KILLed only through kill_child, and the shell's pid gets no signal.
kit c13; mkstub "$k/stubs/sleep" "exec '$real_sleep' \"\$@\""
mkdir "$k/fast"; mkstub "$k/fast/sleep" "exec '$real_sleep' 0.01"
fixture '' "echo \$\$ > '$k/shell'; echo \"\$ORCA_TEST_ROOT\" > '$k/root'
trap '' TERM; sleep 47 & echo \$! > '$k/child'; trap - TERM"
if [ -x "$k/rmonly/rm" ] && [ -x "$k/stubs/rm" ]; then
  set -m
  ( eval "kill() { if [ \"\${1:-}\" = -0 ]; then return 0; fi; local a= s=gone; echo kill >> '$k/log'
      for a in \"\$@\"; do printf 'kill\\t%s\\n' \"\$a\" >> '$k/log'; done
      if builtin kill -0 -- \"\$a\" 2>/dev/null; then s=live; fi; printf 'kill\\t%s\\n' \"\$s\" >> '$k/log'
      builtin kill \"\$@\"; }"
    export -f kill
    PATH="$k/rmonly:$k/fast:$PATH" exec "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" ) > "$k/out" 2>&1 & rpid=$!
  set +m
  n=0; while kill -0 "$rpid" 2>/dev/null && [ $n -lt 600 ]; do sleep 0.1; n=$((n + 1)); done
  if kill -0 "$rpid" 2>/dev/null; then fail "stuck group: run.sh still running 60s after it started"; kill -KILL -- "-$rpid" 2>/dev/null; fi
  wait "$rpid" 2>/dev/null; st=$?; out=$(cat "$k/out")
  P=$(cat "$k/shell" 2>/dev/null) R=$(cat "$k/root" 2>/dev/null)
  assert_status "$st" 1 "stuck group: run.sh exited $st, expected 1"
  assert_contains "$out" "run.sh: gave up on process group $P: still there 10s after KILL" \
    "stuck group: no 'run.sh: gave up on process group $P' in: $out"
  assert_contains "$out" "run.sh: kept $R" "stuck group: no 'run.sh: kept $R' in: $out"
  assert_eq "$(grep '^kill' "$k/log")" \
    "$(printf 'kill\nkill\t-TERM\nkill\t--\nkill\t-%s\nkill\tlive\nkill\nkill\t-KILL\nkill\t--\nkill\t-%s\nkill\tlive' "$P" "$P")" \
    "stuck group: not a TERM, then a KILL, to -$P while it was alive: $(grep '^kill' "$k/log")"
  gone=$(awk -F'\t' -v r="$R" '$1 == "rm" && index($2, r) == 1' "$k/log")
  [ -n "$R" ] && [ -z "$gone" ] || fail "stuck group: an rm named the root or a dir in it ('$R'): $gone"
  clean_log "stuck group"
  for p in shell child; do q=$(cat "$k/$p" 2>/dev/null)
    if [ -z "$q" ]; then fail "stuck group: the fixture never wrote its $p pid"; continue; fi
    n=0; while kill -0 "$q" 2>/dev/null && [ $n -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
    if kill -0 "$q" 2>/dev/null; then fail "stuck group: the fixture's $p ($q) still running 5s after run.sh"
      if [ $p = child ]; then kill_child "$q" "$P"; fi
    fi
  done
else fail "$k: no recording rm, nested run.sh not started"; fi
