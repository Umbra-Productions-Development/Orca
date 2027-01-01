# pretool.sh points Bash reads, searches and writes at the dedicated tools, once per session per kind (#9)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
r=$(new_repo); mkdir "$r/sub"
# run <command> [session_id] [cwd] -> "<exit> <additionalContext>"; a fresh session_id unless one is given
run() { local o s=${2-fresh$RANDOM$RANDOM$RANDOM}
  o=$(hook_json Bash "${3:-$r}" "$1" "$s" | bash "$ORCA_SRC/hooks/pretool.sh" 2>/dev/null); echo "$? $(jq -r '.hookSpecificOutput.additionalContext // ""' <<<"$o" 2>/dev/null)"; }
fires() { local o; o=$(run "$1"); assert_contains "$o" "$2" "'$1' should name $2, got: $o"; assert_eq "${o%% *}" 0 "'$1' exit"; }
quiet() { local o; o=$(run "$1"); assert_eq "$o" "0 " "'$1' should be quiet, got: $o"; }

fires 'cat file' "Read tool"; fires 'head -n 5 f' "Read tool"; fires 'sed -n 1,5p f' "Read tool"
fires 'grep -r pattern dir' "Grep tool"; fires 'grep pat f' "Grep tool"; fires 'grep -A 3 fix f' "Grep tool"
fires 'rg pat' "Grep tool"; fires "find . -name '*.md'" "Glob tool"
fires $'cat > file <<EOF\nbody\nEOF' "Write tool"; fires 'echo x > f' "Write tool"; fires 'echo x >> f' "Edit tool"
fires $'cat <<EOF | tee f\nbody\nEOF' "Write tool"; fires 'sed -i s/a/b/ f' "Edit tool"
fires 'cd sub && cat f' "Read tool"; fires 'bash -c "cat f"' "Read tool"; fires 'cat f | grep x' "Read tool"
fires 'cat a > b' "Write tool"; fires "grep '>' f" "Grep tool"
fires 'cat f' "toolAdvice: false"
fires 'cat f 2>err.log' "Read tool"; fires 'echo x 1>f' "Write tool"; fires 'rg --files' "Glob tool"
fires 'echo x >&f' "Write tool"; fires 'echo x >& f' "Write tool"; fires 'cat - f' "Read tool"; fires 'tail -n 5 app.log' "Read tool"; fires 'less app.log' "Read tool"; fires 'rg x f <<<"$y"' "Grep tool"

quiet 'git log | grep x'; quiet 'git log | head -n 20'; quiet 'git log | grep -A 3 fix'; quiet 'git log | rg fix'
quiet 'cmd | head -5'; quiet 'make > build.log'; quiet 'make | tee build.log'; quiet 'make 2>&1 | tee build.log'; quiet 'make -j$((n<<1)) | tee build.log'; quiet 'make -j$((n << 1)) 2>&1 | tee build.log'
fires $'echo $((1<<3))\ncat f' "Read tool"
quiet 'echo hi > /dev/null'; quiet 'echo x >&2'; quiet 'echo x >&$fd'; quiet 'echo x >&-'; quiet 'echo x >& 2'; quiet 'echo x >&"$fd"'; quiet 'echo x >& "$fd"'; quiet $'cat >&$fd <<EOF\nhi\nEOF'; quiet 'cat <&3 | head -2'; fires 'echo x >&2x' "Write tool"; quiet 'ls 2>&1'; quiet 'ls -la'; quiet "awk '{print}' f"
quiet 'find . -name x -exec rm {} \;'
quiet '{ cat f; }'   # as on main: tool advice reads { as the command word (#204)
quiet 'echo x 2>err.log'
quiet 'tail -f app.log'; quiet 'tail -F app.log'; quiet 'tail --follow=name app.log'; quiet 'less +F app.log'
quiet 'cat -'; quiet 'git show x | cat -'; quiet 'grep pat -'
quiet 'echo x > /dev/stderr'; quiet 'echo x >/dev/tty'; quiet 'printf x > /dev/stdout'
quiet 'echo x | tee /dev/stderr'; quiet 'printf "%s" x | tee /dev/null'; fires 'echo x | tee /dev/null out.txt' "Write tool"
quiet 'rg x <<<"$y"'; quiet $'rg x <<EOF\nbody\nEOF'; quiet 'grep x < f'; quiet 'cat < f'
quiet $'git commit -F - <<EOF\nless noise in tail output\nhead notes.txt\nEOF'
quiet $'git commit -F - <<EOF\nit\'s done\nhead notes.txt\nEOF'

# once per session per kind
o=$(run 'cat one' s1); assert_contains "$o" "Read tool"; assert_eq "${o%% *}" 0 "exit 0 for 'cat one' s1"
assert_eq "$(run 'cat other' s1)" "0 " "second read in a session is quiet"
assert_eq "$(run 'head other.txt' s1)" "0 " "a read by another command in the same session is quiet"
o=$(run 'grep -r x .' s1); assert_contains "$o" "Grep tool" "another kind still fires"; assert_eq "${o%% *}" 0 "exit 0 for 'grep -r x .' s1"
o=$(run 'cat other' s2); assert_contains "$o" "Read tool" "another session fires again"; assert_eq "${o%% *}" 0 "exit 0 for 'cat other' s2"
o=$(run 'cat other' ''); assert_contains "$o" "Read tool" "no session_id: first"; assert_eq "${o%% *}" 0 "exit 0 for 'cat other' ''"
o=$(run 'cat other' ''); assert_contains "$o" "Read tool" "no session_id: every time"; assert_eq "${o%% *}" 0 "exit 0 for 'cat other' ''"
o=$(run 'cat other' '../x'); assert_contains "$o" "Read tool" "unsafe session_id: first"; assert_eq "${o%% *}" 0 "exit 0 for 'cat other' '../x'"
o=$(run 'cat other' '../x'); assert_contains "$o" "Read tool" "unsafe session_id: not a marker"; assert_eq "${o%% *}" 0 "exit 0 for 'cat other' '../x'"
assert_eq "$(ls "$r/.git" | grep -c '^x')" 0 "nothing outside orca-tool-advice/"
assert_eq "$(ls "$r/.git/orca-tool-advice" | grep -c '\.\.')" 0 "no ../x marker"

# toolAdvice: false
off=$(new_repo '{"project":"proj","gate":"true","toolAdvice":false}')
assert_eq "$(run 'cat file' s9 "$off")" "0 " "toolAdvice false: quiet"
str=$(new_repo '{"project":"proj","gate":"true","toolAdvice":"false"}')
assert_contains "$(run 'cat file' s10 "$str")" "Read tool" "only a literal false turns it off, not the string \"false\""

# code-graph advice takes precedence
src=$(new_repo '{"project":"proj","gate":"true","sourceGlob":"src/"}')
o=$(run 'cat src/a.ts' s10 "$src")
assert_contains "$o" "codegraph_explore"; assert_not_contains "$o" "Read tool covers"
