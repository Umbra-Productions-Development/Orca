# Temp-dir safety (#347): a lost or bad temp dir stops the test file before anything runs against it, a TERM, HUP
# or INT to tests/run.sh stops the running file before its temp root goes, and run.sh runs only *.test.sh files.
# The cases reproduce the incident's empty-$d path, so they are contained: each fixture runs through a nested run.sh
# with a recording rm first on its PATH, and its body runs with a PATH of recording stubs alone (rm mkdir git cp ln
# chmod, plus the case's mktemp), with wrap and stub redefined to record. A regression reaches no real rm and no
# path outside this file's TMPDIR, as root too, so there is no root skip.

real_mktemp=$(command -v mktemp) real_sleep=$(command -v sleep)

# mkstub <file> <body>: a /bin/sh script running <body>.
mkstub() { printf '#!/bin/sh\n%s\n' "$2" > "$1"; chmod +x "$1"; }

# kit <case>: k=$TMPDIR/<case> with a log, stubs/ (a recording rm mkdir git cp ln chmod each) and rmonly/ (the
# recording rm alone). A recording tool appends its name, then one "<name><TAB><arg>" line per argument, to the log
# and changes nothing else; the log path is baked in and the script uses builtins only.
kit() { local t b
  k=$TMPDIR/$1; mkdir "$k" "$k/stubs" "$k/rmonly"; : > "$k/log"
  for t in rm mkdir git cp ln chmod; do
    b="echo $t >> '$k/log'; for a in \"\$@\"; do printf '$t\\t%s\\n' \"\$a\" >> '$k/log'; done"
    mkstub "$k/stubs/$t" "$b"; [ $t != rm ] || mkstub "$k/rmonly/rm" "$b"
  done; }

# fixture [setup] <body>: $k/f.test.sh. After lib.sh (run.sh sources it) it sources install-lib.sh, whose links_ok
# probe runs on the real tools and a sound TMPDIR, then redefines wrap and stub to record (the real ones write
# "$d/bin/<tool>" through a redirect no PATH stub intercepts), sets links_ok=1 for link mode, runs [setup], and sets
# PATH to $k/stubs alone before <body>.
fixture() {
  { echo '. "$ORCA_SRC/tests/install-lib.sh"'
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
# without it ignores INT, and bash cannot trap a signal ignored on entry. Any recorded pid still alive is KILLed.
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
  for p in shell child; do q=$(cat "$k/$p" 2>/dev/null)
    if [ -z "$q" ]; then fail "$sig: the fixture never wrote its $p pid"
    elif kill -0 "$q" 2>/dev/null; then fail "$sig: the fixture's $p ($q) outlived run.sh"; kill -KILL "$q" 2>/dev/null; fi
  done
  [ ! -e "$k/mark" ] || fail "$sig: the fixture ran past its wait"
  clean_log "$sig"
done

# Case 7: every temp dir goes through temp_dir and every HOME reset through reset_home. In tests/*.sh but this file,
# which names both strings as patterns, "$(mktemp" stands only in lib.sh's temp_dir and run.sh's root, and
# rm -rf "$HOME" only in install-lib.sh's reset_home.
# hits <string>: file:line:function:text for each line holding <string>, function being the one whose body holds the
# line, as a "name() {" line and a "}" at column 0, or a body closed on its own line, tell.
hits() { awk -v s="$1" '
    FNR == 1 { fn = "" }
    /^[A-Za-z_][A-Za-z0-9_]*\(\) *\{/ { fn = $0; sub(/\(.*/, "", fn) }
    index($0, s) { n = split(FILENAME, p, "/"); print p[n] ":" FNR ":" fn ":" $0 }
    /^\}/ || /^[A-Za-z_][A-Za-z0-9_]*\(\) *\{.*\}[[:space:]]*$/ { fn = "" }' "$ORCA_SRC"/tests/*.sh |
  grep -v '^temp-safety\.test\.sh:'; }
bad=$(hits '$(mktemp' | grep -vE '^lib\.sh:[0-9]+:temp_dir:|^run\.sh:[0-9]+::root=\$\(mktemp -d\)$')
[ -z "$bad" ] || fail "\$(mktemp outside temp_dir; use temp_dir <var> from lib.sh:
$bad"
bad=$(hits 'rm -rf "$HOME"' | grep -vE '^install-lib\.sh:[0-9]+:reset_home:')
[ -z "$bad" ] || fail "rm -rf \"\$HOME\" outside reset_home; use reset_home from install-lib.sh:
$bad"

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
