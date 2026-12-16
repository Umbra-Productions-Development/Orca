# Temp-dir safety (#347): a lost or bad temp dir stops the test file before anything runs against it (each of run.sh's
# mktemp shapes too), and stop_file KILLs the file's group. A signal to tests/run.sh KILLs the running file's group
# before its temp root goes, run.sh starts the test only after its watcher's handshake and only in a group its anchor
# leads, and runs only *.test.sh files, skipping the rest, every test file starts with the guard line, a stub hands on
# past a shim that runs it again, no HOME is ever deleted, and every harness delete goes through safe_rm, which removes
# only a dir under the run's root that holds the run's marker. The cases reproduce the incident's empty-$d path, so they
# are contained: each fixture runs through a nested run.sh with a recording rm first on its PATH, and its body runs with
# a PATH of recording stubs alone (rm mkdir git cp ln chmod mv, plus the case's own), with wrap, wrap_at and stub
# redefined to record; a body that needs a real tool says so and keeps the recording rm first. A
# regression reaches no real rm and no path outside this file's TMPDIR, as root too, so there is no root skip. A stub
# that hands on to a real tool is written by lib.sh's wrap_at, never from a command -v path (case 19).

# mkstub <file> <body>: a /bin/sh script running <body>.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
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
# probe runs on the real tools and a sound TMPDIR, sets k to this case's kit, redefines wrap, wrap_at (copy mode
# calls it directly) and stub to record (the real ones write their file through a redirect no PATH stub intercepts),
# sets links_ok=1 for link mode, runs [setup], and sets PATH to $k/stubs alone before <body>.
fixture() {
  { echo '. "$ORCA_SRC/tests/install-lib.sh"'
    echo "k='$k'"
    echo "wrap() { printf 'wrap\\t%s\\n' \"\$d/bin/\$1\" >> '$k/log'; }"
    echo "wrap_at() { printf 'wrap_at\\t%s\\n' \"\$1\" >> '$k/log'; }"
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

# outside: each argument in $k/log, not an option, that does not lie under this file's TMPDIR.
outside() { awk -F'\t' -v t="$TMPDIR/" 'NF > 1 && $2 !~ /^-/ && index($2, t) != 1' "$k/log"; }
clean_log() { local o; o=$(outside); [ -z "$o" ] || fail "$1: a stub got a path outside this file's TMPDIR:
$o"; }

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
kit c1; wrap_at "$k/stubs/mktemp" mktemp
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
# without it ignores INT, and bash cannot trap a signal ignored on entry. A recorded pid still alive fails the case,
# and nothing is signalled through it: a leftover sleep 47 ends on its own.
for sig in TERM HUP INT; do
  case $sig in TERM) want=143;; HUP) want=129;; INT) want=130;; esac
  kit "c6-$sig"; wrap_at "$k/stubs/sleep" sleep
  fixture '' "echo \$\$ > '$k/shell'; sleep 47 & echo \$! > '$k/child'; wait; : > '$k/mark'"
  [ -x "$k/rmonly/rm" ] || { fail "$sig: no recording rm, nested run.sh not started"; continue; }
  set -m; PATH="$k/rmonly:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1 & rpid=$!; set +m
  n=0; until [ -s "$k/child" ] || [ $n = 100 ]; do sleep 0.1; n=$((n + 1)); done
  kill -s "$sig" "$rpid" 2>/dev/null
  n=0; while kill -0 "$rpid" 2>/dev/null && [ $n -lt 200 ]; do sleep 0.1; n=$((n + 1)); done
  if kill -0 "$rpid" 2>/dev/null; then fail "$sig: run.sh still running 20s after the signal"; kill -KILL -- "-$rpid" 2>/dev/null; fi
  wait "$rpid" 2>/dev/null; st=$?
  assert_status "$st" "$want" "$sig: run.sh exited $st, expected $want"
  for p in shell child; do q=$(cat "$k/$p" 2>/dev/null)
    if [ -z "$q" ]; then fail "$sig: the fixture never wrote its $p pid"
    elif kill -0 "$q" 2>/dev/null; then fail "$sig: the fixture's $p ($q) outlived run.sh"; fi
  done
  [ ! -e "$k/mark" ] || fail "$sig: the fixture ran past its wait"
  clean_log "$sig"
done

# Case 7: every temp dir goes through temp_dir, every test file starts with the guard line, no rm names a whole
# HOME, and every harness delete goes through safe_rm. In tests/*.sh but this file, which names the patterns:
# "$(mktemp" or "`mktemp" stands only at lib.sh's line in temp_dir and run.sh's root line; no rm command has a whole
# HOME as an argument; and in run.sh, lib.sh, install-lib.sh and safe-rm.sh, an rm command with a $ in its arguments
# stands only in safe_rm. In each tests/*.test.sh, this file included, the first line that is neither blank nor a
# comment is the guard line. Comments count.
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
bad=$({ hits '$(mktemp'; hits '`mktemp'; } | awk '!seen[$0]++' |
  grep -vE '^lib\.sh:[0-9]+:temp_dir:[[:space:]]*_temp_dir_v=\$\(mktemp -d\); _temp_dir_s=\$\?$|^run\.sh:[0-9]+::root=\$\(mktemp -d\)$')
[ -z "$bad" ] || fail "\$(mktemp or \`mktemp outside temp_dir; use temp_dir <var> from lib.sh:
$bad"
# The guard line, exact, as the first line of each test file that is neither blank nor a comment.
read -r guard_line <<'EOF'
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
EOF
bad=
for t in "$ORCA_SRC"/tests/*.test.sh; do
  first=$(awk '!/^[[:space:]]*(#|$)/ { print; exit }' "$t")
  [ "$first" = "$guard_line" ] || bad+="${t##*/}: $first"$'\n'
done
[ -z "$bad" ] || fail "the guard line is not the first line that is neither blank nor a comment in:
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

# Case 8: run.sh skips a file that is not a test. test-affected once handed it run.sh itself, which sourced as a
# test ran run.sh again on the same arguments until fork failed. A plain file and a *.test.sh link to it (where
# symlinks work) each get a SKIP line at column 0, no "==" line and no count, and are never sourced: each writes the
# marker if sourced. A passing f.test.sh still runs. Skips alone pass; a bare run.sh that finds no test file fails.
# None of the inputs is run.sh, so a regression cannot recurse.
kit c8; fixture '' ':'
echo ": > '$k/mark'" > "$k/plain.sh"; skipped=("$k/plain.sh")
ln -s "$k/plain.sh" "$k/lnk" 2>/dev/null && [ -L "$k/lnk" ] && mv "$k/lnk" "$k/link.test.sh" && skipped+=("$k/link.test.sh")
nest "${skipped[@]}" "$k/f.test.sh"
assert_status "$st" 0 "skip: run.sh exited $st, expected 0: $out"
for f in "${skipped[@]}"; do
  grep -qxF -- "SKIP: $f is not a test file" <<<"$out" || fail "skip: no 'SKIP: $f is not a test file' line in: $out"
  assert_not_contains "$out" "== ${f##*/}" "skip: $f got an '==' line: $out"
done
grep -qxF -- "1/1 test files passed, ${#skipped[@]} skipped" <<<"$out" ||
  fail "skip: no '1/1 test files passed, ${#skipped[@]} skipped' line in: $out"
[ ! -e "$k/mark" ] || fail "skip: a skipped file was sourced"
nest "$k/plain.sh"
assert_status "$st" 0 "skip alone: run.sh exited $st, expected 0: $out"
grep -qxF -- "0/0 test files passed, 1 skipped" <<<"$out" ||
  fail "skip alone: no '0/0 test files passed, 1 skipped' line in: $out"
[ ! -e "$k/mark" ] || fail "skip alone: the skipped file was sourced"
mkdir "$k/bare"; cp "$ORCA_SRC/tests/run.sh" "$ORCA_SRC/tests/safe-rm.sh" "$k/bare/"
PATH="$k/rmonly:$PATH" "$k/bare/run.sh" > "$k/out" 2>&1; st=$?; out=$(cat "$k/out")
assert_status "$st" 1 "bare run: run.sh exited $st, expected 1: $out"
assert_contains "$out" "  FAIL: no such file: " "bare run: no 'FAIL: no such file' in: $out"
grep -qxF -- "0/1 test files passed" <<<"$out" || fail "bare run: no '0/1 test files passed' line in: $out"
clean_log "skip"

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

# Case 11: guard refuses a HOME or a CLAUDE_CONFIG_DIR that is the real HOME, a dir above it, a dir outside $d or a
# symlink in $d to one, so install.sh never runs there; HOME=$d/home/ passes, and so does a config dir $d/cfg that
# does not exist yet. A config dir is resolved through its nearest existing dir, and a . or .. past that dir is
# refused. The fake real HOME and the dir above it lie inside $d, so each refusal is guard's own check. The
# fixture's install.sh only records its HOME and CLAUDE_CONFIG_DIR, with builtins, and inst's cat passes through to
# the real one.
kit c11; wrap_at "$k/stubs/cat" cat
fixture "$(cat <<'EOF'
temp_dir d; mkdir -p "$d/home" "$d/bin" "$d/src" "$d/up/home" "$d/x" "$TMPDIR/out"
ORCA_TEST_REAL_HOME=$d/up/home SRC=$d/src
printf 'printf "%%s|%%s\\n" "$HOME" "${CLAUDE_CONFIG_DIR:-}" >> "%s"\n' "$k/ran" > "$SRC/install.sh"
links=0; ln -s "$TMPDIR/out" "$d/out" 2>/dev/null && [ -L "$d/out" ] && links=1
printf '%s\n%s\n' "$d" "$links" > "$k/paths"
EOF
)" "$(cat <<'EOF'
for h in "$d/up/home" "$d/up" "$TMPDIR/out" "$d/home/"; do ( HOME=$h inst ); done
[ "$links" = 0 ] || ( HOME=$d/out inst )
for c in "$d/x/../.." "$d/y/../.." "$d/up/home" "$d/cfg"; do ( HOME=$d/home/ CLAUDE_CONFIG_DIR=$c inst ); done
[ "$links" = 0 ] || ( HOME=$d/home/ CLAUDE_CONFIG_DIR=$d/out inst )
EOF
)"; nest
d='' links=0; { read -r d; read -r links; } < "$k/paths"
for r in "HOME is the real HOME: $d/up/home" "HOME is above the real HOME: $d/up" \
  "HOME is outside the sandbox: ${d%/*}/out" "CLAUDE_CONFIG_DIR is above the real HOME: $d/x/../.." \
  "CLAUDE_CONFIG_DIR has . or .. past its nearest existing dir: $d/y/../.." \
  "CLAUDE_CONFIG_DIR is the real HOME: $d/up/home"; do
  assert_contains "$out" "  FAIL: guard: $r" "guard: no 'FAIL: guard: $r' in: $out"
done
if [ "$links" = 1 ]; then
  for n in HOME CLAUDE_CONFIG_DIR; do
    assert_contains "$out" "  FAIL: guard: $n is outside the sandbox: $d/out" \
      "guard: no 'FAIL: guard: $n is outside the sandbox: $d/out' in: $out"
  done
fi
assert_eq "$(cat "$k/ran" 2>/dev/null)" "$d/home/|"$'\n'"$d/home/|$d/cfg" \
  "guard: install.sh ran other than twice, with HOME=$d/home/ and no config dir, then with $d/cfg: $(cat "$k/ran" 2>/dev/null)"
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

# Case 14: run.sh checks its own mktemp -d. A stub mktemp on its PATH, after the recording rm, with TMPDIR=$k/tmp,
# exits 1 printing a dir that does not exist, prints a regular file in TMPDIR, or prints a dir outside TMPDIR. Each
# stops run.sh with its message and exit 1 before any file runs and before any rm, and marks nothing. There is no
# empty shape: with the checks gone it would mark /.
for shape in gone file outside; do
  kit "c14-$shape"; mkdir "$k/tmp" "$k/mk" "$k/outside"; : > "$k/tmp/afile"
  case $shape in
    gone) mkstub "$k/mk/mktemp" "echo '$k/gone'; exit 1"; want="run.sh: mktemp -d failed";;
    file) mkstub "$k/mk/mktemp" "echo '$k/tmp/afile'"; want="run.sh: mktemp -d failed";;
    outside) mkstub "$k/mk/mktemp" "echo '$k/outside'"; want="run.sh: mktemp -d gave a dir outside ";;
  esac
  echo ": > '$k/mark'" > "$k/f.test.sh"
  TMPDIR=$k/tmp PATH="$k/rmonly:$k/mk:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?
  out=$(cat "$k/out")
  assert_status "$st" 1 "run.sh's mktemp, $shape: exited $st, expected 1: $out"
  assert_contains "$out" "$want" "run.sh's mktemp, $shape: no '$want' in: $out"
  [ "$shape" != outside ] || assert_contains "$out" ": $k/outside" "run.sh's mktemp, outside: $k/outside not named: $out"
  if grep -q '^== ' <<<"$out"; then fail "run.sh's mktemp, $shape: a file ran: $out"; fi
  if grep -qx rm "$k/log"; then fail "run.sh's mktemp, $shape: an rm ran: $(cat "$k/log")"; fi
  [ ! -e "$k/mark" ] || fail "run.sh's mktemp, $shape: the file ran"
  [ ! -e "$k/outside/.orca-test-dir" ] || fail "run.sh's mktemp, $shape: run.sh marked $k/outside"
done

# probe [<dir> <signal>]: $k/probe/rm, a recording rm that deletes nothing and asks whether the fixture's child is
# alive. It sends "ping" on fd 9 and reads fd 8, whose only writer is the live child, which answers "alive"; a dead
# child has closed it, so the read ends on EOF. It prints "probe: rm <dir>: LIVE" or "probe: rm <dir>: none" on its
# stdout, which is run.sh's, never on stderr, <dir> being "root" or "root/<n>" for run.sh's own deletes, and "no fds
# 8 and 9" in place of the answer when it does not hold them. With <dir> and <signal>, at its first call for <dir> it
# also sends <signal> to its parent, run.sh, once: $k/sent marks it sent. A fifo ping, not kill -0: a KILLed process
# answers kill -0 until it is reaped.
probe() { mkdir "$k/probe"; mkstub "$k/probe/rm" "log='$k/log' sent='$k/sent' at='${1-}' sig='${2-}'
$(cat <<'EOF'
echo rm >> "$log"; last=; for a in "$@"; do printf 'rm\t%s\n' "$a" >> "$log"; last=$a; done
case $last in "$ORCA_TEST_ROOT") what=root;; "$ORCA_TEST_ROOT"/*) what=root/${last#"$ORCA_TEST_ROOT"/};; *) what=$last;; esac
if { true >&8 && true >&9; } 2>/dev/null; then
  echo ping >&9
  if read -r a <&8; then echo "probe: rm $what: LIVE"; else echo "probe: rm $what: none"; fi
else echo "probe: rm $what: no fds 8 and 9"; fi
if [ -n "$at" ] && [ "$what" = "$at" ] && [ ! -e "$sent" ]; then : > "$sent"; kill -s "$sig" "$PPID"; fi
EOF
)"; }
# fifos: fresh fifos $k/p1 and $k/P2, open on fd 9 (p1, read-write: the probe's pings and the test's bye) and fd 8
# (P2's read end). fd 7 holds a write end of P2 only for the open, which would block without one, so no write end
# of P2 is held here.
fifos() { mkfifo "$k/p1" "$k/P2"; exec 9<>"$k/p1"; exec 7<>"$k/P2"; exec 8<"$k/P2"; exec 7>&-; }
# signalled <signal> <before>: case 15's run in this kit, whose probe is made. Fresh fifos; a fixture that runs
# <before>, then starts its child and waits for it; run.sh in the background, the probe first on its PATH and its
# stdout and stderr on the fifo out, read until "ready" or EOF; <signal> to run.sh's pid alone (a job started without
# set -m) once "ready" is read; "bye" on fd 9 once run.sh has exited, then the rest of out. Sets st and out; returns
# 1, failing, when the fixture was never ready, and then sends nothing. Nothing waits on a timer.
signalled() { local l ready=
  fifos; mkfifo "$k/out"
  fixture '' "$2
$(cat <<'EOF'
( exec 5>"$k/P2"; echo ready; exec >/dev/null 2>&1; while read -r l <&9; do case $l in (ping) echo alive >&5;; (*) exit;; esac; done ) &
wait
EOF
)"
  PATH="$k/probe:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1 &
  exec 6<"$k/out"; out=''
  while IFS= read -r l <&6; do out+=$l$'\n'; [ "$l" != ready ] || { ready=1; break; }; done
  [ -z "$ready" ] || kill -s "$1" %%
  wait %%; st=$?
  echo bye >&9
  while IFS= read -r l <&6 || [ -n "$l" ]; do out+=$l$'\n'; done
  exec 6<&- 8<&- 9<&-
  [ -n "$ready" ] || { fail "$1: fixture never ready: $out"; return 1; }; }
# lines <ERE>: how many lines of out match <ERE>.
lines() { grep -cE -- "$1" <<<"$out"; }

# Case 15: a signal to run.sh stops the running file before its root goes. The file's child prints "ready", then
# answers each "ping" on fd 9 with "alive" on P2 and ends on any other line. Once "ready" is read, the test sends
# TERM, then in a fresh kit USR1 (outside TERM, HUP and INT), to run.sh's pid alone. run.sh must exit 128+signal, its
# delete of the root must find the child gone ("none"), and no delete may find it alive. out stays open until run.sh
# has exited, and "bye" on fd 9 ends a child left alive.
for sig in TERM USR1; do
  want=$((128 + $(kill -l "$sig")))
  kit "c15-$sig"; probe; signalled "$sig" '' || continue
  assert_status "$st" "$want" "$sig: run.sh exited $st, expected $want: $out"
  grep -qx 'probe: rm root: none' <<<"$out" || fail "$sig: no 'probe: rm root: none' line: $out"
  assert_not_contains "$out" ": LIVE" "$sig: the fixture's child was alive at a delete: $out"
  clean_log "$sig"
done

# Case 16: the anchor KILLs what a file left. The file waits for its child's "ready" through read -r _ < <(child)
# and ends, passing, with the child still running; the probe rm asks it at run.sh's delete of the file's dir. run.sh
# runs in the foreground with its output in a file; "bye" on fd 9 after it has exited ends a child left alive.
kit c16; probe; fifos
fixture '' "$(cat <<'EOF'
child() { exec 5>"$k/P2"; echo ready; exec >/dev/null 2>&1; while read -r l <&9; do case $l in ping) echo alive >&5;; *) exit;; esac; done; }
read -r _ < <(child)
EOF
)"
PATH="$k/probe:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?
echo bye >&9; exec 8<&- 9<&-; out=$(cat "$k/out")
assert_status "$st" 0 "anchor KILL: run.sh exited $st, expected 0: $out"
assert_contains "$out" "1/1 test files passed" "anchor KILL: the file did not pass: $out"
grep -qx 'probe: rm root/1: none' <<<"$out" || fail "anchor KILL: no 'probe: rm root/1: none' line: $out"
assert_not_contains "$out" ": LIVE" "anchor KILL: the child the file left was alive at a delete: $out"
if grep -qE 'Killed|Terminated' <<<"$out"; then fail "anchor KILL: a job-status line: $out"; fi
clean_log "anchor KILL"

# Case 17: run.sh refuses to start with TERM ignored on entry, since it could not trap a TERM sent to stop it.
kit c17; echo ": > '$k/mark'" > "$k/f.test.sh"
( trap '' TERM; PATH="$k/rmonly:$PATH" exec "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" ) > "$k/out" 2>&1; st=$?
out=$(cat "$k/out")
assert_status "$st" 1 "TERM ignored: run.sh exited $st, expected 1: $out"
assert_contains "$out" "run.sh: TERM is ignored on entry; not started" "TERM ignored: no refusal in: $out"
if grep -q '^== ' <<<"$out"; then fail "TERM ignored: a file ran: $out"; fi
if grep -qx rm "$k/log"; then fail "TERM ignored: an rm ran: $(cat "$k/log")"; fi
[ ! -e "$k/mark" ] || fail "TERM ignored: the file ran"

# Case 18: a signal a file sends to its own group. The child ignores TERM, so TERM alone cannot end it; the file
# sends kill -TERM -- -$$ and would write the marker after it. The KILL traps in the anchor and its watcher end the
# whole group, the child included, before the file's dir goes, and the file fails.
kit c18; probe; fifos
fixture '' "$(cat <<'EOF'
child() { trap '' TERM; exec 5>"$k/P2"; echo ready; exec >/dev/null 2>&1; while read -r l <&9; do case $l in ping) echo alive >&5;; *) exit;; esac; done; }
read -r _ < <(child)
kill -TERM -- -$$
: > "$k/mark"
EOF
)"
PATH="$k/probe:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?
echo bye >&9; exec 8<&- 9<&-; out=$(cat "$k/out")
assert_status "$st" 1 "group TERM: run.sh exited $st, expected 1: $out"
assert_contains "$out" "  FAIL: failed asserts, or exited before its end" "group TERM: no FAIL line for the file: $out"
assert_contains "$out" "0/1 test files passed" "group TERM: the file did not fail: $out"
[ ! -e "$k/mark" ] || fail "group TERM: the file ran past the TERM"
grep -qx 'probe: rm root/1: none' <<<"$out" || fail "group TERM: no 'probe: rm root/1: none' line: $out"
assert_not_contains "$out" ": LIVE" "group TERM: the child was alive at a delete: $out"
clean_log "group TERM"

# Case 19: a stub that a shim runs again moves on (design.md "The stub writer"). Outside any fixture and nested
# run.sh: $k/standin/rm stands in for a guard that runs the first rm on its own PATH, and refuses a second entry, so
# a stub that hands it the call twice fails with 97 and never loops. $k/rec'rm/rm records, from a dir whose name holds
# a '. Each stub is written under its shape's PATH and run as install.sh runs a wrapped tool, on a PATH of stubs.
kit c19; mkdir "$k/standin" "$k/rec'rm" "$k/tools" "$k/sb"
wrap_at "$k/tools/chmod" chmod
cp "$k/rmonly/rm" "$k/rec'rm/rm"
mkstub "$k/standin/rm" "$(cat <<EOF2
[ -z "\${_c19_standin-}" ] || { echo 'standin: entered twice' >&2; exit 97; }
_c19_standin=1; export _c19_standin; echo standin >> '$k/log'
IFS=:; for e in \$PATH; do [ -f "\$e/rm" ] && [ -x "\$e/rm" ] && [ ! "\$e/rm" -ef "\$0" ] && exec "\$e/rm" "\$@"; done
echo 'standin: no rm' >&2; exit 127
EOF2
)"
# shape <n> <PATH>: writes $k/sb/rm under <PATH> and runs it; sets st and err, and empties the log first.
shape() { : > "$k/log"; rm_stub_st=0; ( PATH=$2; wrap_at "$k/sb/rm" rm ) || rm_stub_st=$?
  assert_status "$rm_stub_st" 0 "case 19 shape $1: wrap_at returned $rm_stub_st"
  err=$(PATH="$k/sb" rm -f "$k/x" 2>&1); st=$?; }
shape 1 "$k/standin:$k/rec'rm:$k/tools"
assert_status "$st" 0 "case 19 shape 1: exited $st: $err"
assert_eq "$(cat "$k/log")" "standin
rm
rm	-f
rm	$k/x" "case 19 shape 1: the stand-in did not hand on to the recording rm once"
shape 2 "$k/standin:$k/tools"
assert_status "$st" 126 "case 19 shape 2: exited $st: $err"
assert_eq "$err" "wrap: rm: each rm on the caller's PATH ran the sandbox's rm again" "case 19 shape 2: stderr"
assert_eq "$(cat "$k/log")" standin "case 19 shape 2: the log"
shape 3 "$k/tools"
assert_status "$st" 127 "case 19 shape 3: exited $st: $err"
assert_eq "$err" "wrap: rm: not on the caller's PATH" "case 19 shape 3: stderr"
err=$( ( PATH=$k/tools; wrap_at "$k/sb/a-b" a-b ) 2>&1 ); st=$?
assert_status "$st" 1 "case 19 shape 4: wrap_at returned $st"
assert_eq "$err" "wrap: a-b: not a shell name" "case 19 shape 4: stderr"
[ ! -e "$k/sb/a-b" ] || fail "case 19 shape 4: wrap_at wrote $k/sb/a-b"
clean_log "case 19"

# Case 20: a watcher gone before "ready" runs no test. The nested run.sh runs in a subshell that exports a function
# trap wrapping the builtin: called in a subshell with kill -KILL 0 as its action, it KILLs its own shell first. Only
# the anchor's watcher sets that trap in a subshell, so the watcher dies before "ready", and the test side must say
# so and not run the file, which would write the marker.
kit c20; echo ": > '$k/mark'" > "$k/f.test.sh"
(
  trap() { if [ "$BASH_SUBSHELL" -gt 0 ] && [ "${1-}" = 'kill -KILL 0' ]; then sh -c 'kill -KILL $PPID'; fi; builtin trap "$@"; }
  export -f trap
  PATH="$k/rmonly:$PATH" exec "$ORCA_SRC/tests/run.sh" "$k/f.test.sh"
) > "$k/out" 2>&1; st=$?; out=$(cat "$k/out")
assert_contains "$out" "run.sh: $k/f.test.sh: its watcher ended before the test started; not run" \
  "watcher gone: no 'its watcher ended before the test started' line in: $out"
[ ! -e "$k/mark" ] || fail "watcher gone: the file ran"
assert_contains "$out" "0/1 test files passed" "watcher gone: the file did not fail: $out"
assert_status "$st" 1 "watcher gone: run.sh exited $st, expected 1: $out"
clean_log "watcher gone"

# Case 21: a refused root delete on a signal is reported. Case 15's TERM run, with the fixture first writing another
# token into the nested run.sh's root marker: the handler's delete of the root is refused, and both lines reach out.
kit c21; probe
if signalled TERM "echo \"\$ORCA_TEST_ROOT\" > '$k/root'; printf '%s\\n' 0123456789abcdef0123456789abcdef > \"\$ORCA_TEST_ROOT/.orca-test-dir\""; then
  R=; read -r R < "$k/root"
  assert_status "$st" 1 "refused on a signal: run.sh exited $st, expected 1: $out"
  assert_contains "$out" "safe_rm: refused $R: its .orca-test-dir holds another token" \
    "refused on a signal: no 'safe_rm: refused $R: its .orca-test-dir holds another token' in: $out"
  assert_contains "$out" "run.sh: kept $R" "refused on a signal: no 'run.sh: kept $R' in: $out"
  [ "$(lines '^probe: rm root:')" = 0 ] || fail "refused on a signal: the root reached rm: $out"
  clean_log "refused on a signal"
fi

# Case 22: a repeated signal runs the handler once. Case 15's TERM run, with a probe that sends HUP to run.sh once, at
# its call for the root, the delete inside the handler. The handler ignores its signals first, so the HUP neither
# deletes the root again nor changes the exit.
kit c22; probe root HUP
if signalled TERM ''; then
  [ -e "$k/sent" ] || fail "repeated signal: the probe never sent its HUP: $out"
  assert_status "$st" 143 "repeated signal: run.sh exited $st, expected 143: $out"
  [ "$(lines '^probe: rm root:')" = 1 ] && grep -qx 'probe: rm root: none' <<<"$out" ||
    fail "repeated signal: not exactly one 'probe: rm root: none' line: $out"
  assert_not_contains "$out" ": LIVE" "repeated signal: the fixture's child was alive at a delete: $out"
  clean_log "repeated signal"
fi

# Case 23: a test cannot move the anchor's marker. A top-level set -- leaves the marker where run.sh looks for it, and
# an assignment to the anchor's marker name stops the test and writes nothing where it pointed.
kit c23; echo 'set -- x x "$TMPDIR/none/ok" x' > "$k/f.test.sh"; nest
assert_status "$st" 0 "set --: run.sh exited $st, expected 0: $out"
assert_contains "$out" "1/1 test files passed" "set --: the file did not pass: $out"
echo "_anchor_ok='$k/elsewhere'" > "$k/f.test.sh"; nest
assert_contains "$out" "readonly variable" "_anchor_ok: no 'readonly variable' in: $out"
assert_contains "$out" "  FAIL: failed asserts, or exited before its end" "_anchor_ok: no FAIL line for the file: $out"
assert_contains "$out" "0/1 test files passed" "_anchor_ok: the file did not fail: $out"
assert_status "$st" 1 "_anchor_ok: run.sh exited $st, expected 1: $out"
[ ! -e "$k/elsewhere" ] || fail "_anchor_ok: the marker went where the test pointed: $k/elsewhere"
clean_log "anchor marker"

# Case 24: a signal at a file's own delete still deletes the root. The file passes and leaves nothing; the probe
# sends TERM to run.sh once, at its call for the file's dir, so the handler runs inside that safe_rm, whose locals
# must not hide run.sh's root and base.
kit c24; probe root/1 TERM; echo : > "$k/f.test.sh"
PATH="$k/probe:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?; out=$(cat "$k/out")
[ -e "$k/sent" ] || fail "TERM at a file's delete: the probe never sent its TERM: $out"
assert_status "$st" 143 "TERM at a file's delete: run.sh exited $st, expected 143: $out"
[ "$(lines '^probe: rm root/1:')" -ge 1 ] || fail "TERM at a file's delete: no probe line for root/1: $out"
[ "$(lines '^probe: rm root:')" = 1 ] || fail "TERM at a file's delete: not exactly one probe line for the root: $out"
if grep -qE 'refused|kept' <<<"$out"; then fail "TERM at a file's delete: a refused or kept line: $out"; fi
clean_log "TERM at a file's delete"

# Case 25: the anchor runs no file in a group it does not lead. A copy of run.sh without its set -m and set +m lines,
# beside copies of lib.sh and safe-rm.sh, starts the anchor in run.sh's own group, where its kill -KILL 0 would reach
# run.sh's caller. setsid -w gives the copy a group of its own, so only that group could be KILLed. The anchor must say
# so and not run the file, which would write the marker, and the copy must exit 1, never 137. Where setsid is absent,
# as on macOS, the case is not run and says so.
kit c25
if command -v setsid >/dev/null; then
  mkdir "$k/tests"; cp "$ORCA_SRC/tests/lib.sh" "$ORCA_SRC/tests/safe-rm.sh" "$k/tests/"
  grep -vx '  set [-+]m' "$ORCA_SRC/tests/run.sh" > "$k/tests/run.sh"
  echo ": > '$k/mark'" > "$k/f.test.sh"
  PATH="$k/rmonly:$PATH" setsid -w "$BASH" "$k/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?; out=$(cat "$k/out")
  assert_contains "$out" "run.sh: $k/f.test.sh got no process group of its own; not run" \
    "no group: no 'got no process group of its own; not run' line in: $out"
  [ ! -e "$k/mark" ] || fail "no group: the file ran"
  assert_status "$st" 1 "no group: run.sh exited $st, expected 1 (137: its group was KILLed): $out"
  clean_log "no group"
else
  echo "  note: no setsid; case 25 not run"
fi
