# Temp-dir safety (#347): a lost or bad temp dir stops the test file before anything runs against it, and a TERM,
# HUP or INT to tests/run.sh stops the running file before its temp root goes. The cases reproduce the incident's
# empty-$d path, so they are contained: each fixture runs through a nested run.sh with a recording rm first on its
# PATH, and its body runs with a PATH of recording stubs alone (rm mkdir git cp ln chmod, plus the case's mktemp),
# with wrap and stub redefined to record. A regression reaches no real rm and no path outside this file's TMPDIR,
# as root too, so there is no root skip.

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

# nest: run $k/f.test.sh through a nested tests/run.sh with $k/rmonly first on its PATH; sets st, and out from
# $k/out (a file, not a $(...), so a stray fixture cannot hold this file open). Refuses without the recording rm.
nest() {
  [ -x "$k/rmonly/rm" ] && [ -x "$k/stubs/rm" ] || { fail "$k: no recording rm, nested run.sh not started"; return 1; }
  PATH="$k/rmonly:$PATH" "$ORCA_SRC/tests/run.sh" "$k/f.test.sh" > "$k/out" 2>&1; st=$?; out=$(cat "$k/out"); }

# outside: each argument in $k/log, not an option, that does not lie under this file's TMPDIR.
outside() { awk -F'\t' -v t="$TMPDIR/" 'NF > 1 && $2 !~ /^-/ && index($2, t) != 1' "$k/log"; }
clean_log() { local o; o=$(outside); [ -z "$o" ] || fail "$1: a stub got a path outside this file's TMPDIR:
$o"; }
