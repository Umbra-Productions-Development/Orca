# pretool.sh gates a push in the repo it pushes (cd, -C, --git-dir), not the session's cwd (#30)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
hook() { hook_json Bash "$1" "$2" | bash "$ORCA_SRC/hooks/pretool.sh" 2>/dev/null; echo $?; }
# hook_cpu <cwd> <command>: the hook's exit code and its CPU time (user+sys) in ms, which load does not inflate
hook_cpu() {
  local TIMEFORMAT='%3U %3S'
  { time hook "$@"; } 2>&1 | awk 'NR==1{rc=$0} NR==2{gsub(",","."); printf "%s %d\n", rc, ($1+$2)*1000}'
}
r=$(new_repo); d=$(dirname "$r")
git -C "$r" worktree add -q -b fresh "$d/fresh"; git -C "$r" worktree add -q -b stale "$d/stale"; git -C "$r" worktree add -q -b spaced "$d/fresh wt"
for w in "$r" "$d/fresh" "$d/stale" "$d/fresh wt"; do (cd "$w" && orca-lc gate >/dev/null); done
echo edit >> "$r/README"; echo edit >> "$d/stale/README"   # main checkout and stale: marker no longer matches
temp_dir plain; git init -q "$plain/p"                 # a repo without .orca/config.json

assert_eq "$(hook "$r" 'git push')" 2 "plain push from a stale cwd"
assert_eq "$(hook "$r" $'cat > notes <<EOF\ngit push origin main\nEOF' | tail -1)" 2 "a heredoc body line is gated, as on main"
assert_eq "$(hook "$r" $'cat > notes <<EOF\nEOF\ngit push' | tail -1)" 2 "a push after the heredoc terminator is gated"
assert_eq "$(hook "$r" $'n=$((1<<3))\ngit push origin main' | tail -1)" 2 "arithmetic << is no heredoc: the push after it is gated"
assert_eq "$(hook "$r" $'((x<<=2))\ngit push' | tail -1)" 2 "(( << )) is no heredoc either"
assert_eq "$(hook "$r" $'echo $[x<<y]\ngit push origin main' | tail -1)" 2 "\$[ << ] arithmetic is no heredoc"
assert_eq "$(hook "$r" $'git status # see <<EOF\ngit push origin main' | tail -1)" 2 "<< in a comment is no heredoc"
assert_eq "$(hook "$r" $'ls # a<<b\ngit push' | tail -1)" 2 "<< in a comment after a word is no heredoc"
assert_eq "$(hook "$r" $'# don\'t forget\ngit push' | tail -1)" 2 "a quote in a comment opens nothing"
assert_eq "$(hook "$r" 'echo a#b; git push' | tail -1)" 2 "# inside a word is no comment"
assert_eq "$(hook "$r" 'echo ${x:- #y}; git push' | tail -1)" 2 "# after a space inside \${ } is no comment"
assert_eq "$(hook "$r" 'echo ${x/ #/}; git push' | tail -1)" 2 "# in a \${ } pattern is no comment"
assert_eq "$(hook "$r" 'a=${b:-x #}; git push' | tail -1)" 2 "# in an assignment's \${ } is no comment"
assert_eq "$(hook "$r" 'echo `echo #`; git push' | tail -1)" 2 "# inside backticks is no comment"
assert_eq "$(hook "$r" $'echo $[ 1 # ]\n>out git push' | tail -1)" 2 "# inside \$[ ] is no comment"
assert_eq "$(hook "$r" $'echo $[(1+(2))]; ((x<<y))\ngit push' | tail -1)" 2 "a )) inside \$[ ] ends no (( )): the next-line push is gated"
# no heredoc or comment hides a push (#9, PR #144 review)
assert_eq "$(hook "$r" $'echo ${x/<<EOF/}\ngit push' | tail -1)" 2 "<< inside \${ } hides nothing"
assert_eq "$(hook "$r" $'echo `echo <<EOF`\ngit push' | tail -1)" 2 "<< inside backticks hides nothing"
assert_eq "$(hook "$r" $'(( (1+(2)) <<x ))\ngit push' | tail -1)" 2 "an inner )) leaves (( )) open: the next-line push is gated"
assert_eq "$(hook "$r" $'echo $(( (1+(2)) <<x ))\ngit push' | tail -1)" 2 "an inner )) leaves \$(( )) open: the next-line push is gated"
assert_eq "$(hook "$r" $'(( (1+(2)) <<x ))\ngit push\nx' | tail -1)" 2 "a shift with a matching later line is still no heredoc"
assert_eq "$(hook "$r" 'echo ${x:-$(echo }) #}; git push' | tail -1)" 2 "} in \$( ) inside \${ } hides nothing"
assert_eq "$(hook "$r" 'echo ${x:-`echo }` #}; git push' | tail -1)" 2 "} in backticks inside \${ } hides nothing"
assert_eq "$(hook "$r" $'echo $(cat <<EOF\nhi\nEOF)\ngit push' | tail -1)" 2 "heredoc in \$( ) ending on EOF) hides nothing"
assert_eq "$(hook "$r" $'echo `cat <<EOF\nhi\nEOF`\ngit push' | tail -1)" 2 "heredoc in backticks ending on EOF\` hides nothing"
assert_eq "$(hook "$r" $'((cd .) ) # it\'s\ngit push' | tail -1)" 2 "an apostrophe after an unclosed (( hides nothing"
assert_eq "$(hook "$r" $'cat > notes <<EOF\ngit push origin main' | tail -1)" 2 "an unterminated heredoc hides nothing"
assert_eq "$(hook "$r" $'echo $(cat <<EOF\nit\'s\nEOF)\ngit push' | tail -1)" 2 "a quote in a heredoc body in \$( ) hides nothing"
assert_eq "$(hook "$r" $'echo `cat <<EOF\na"b\nEOF`\ngit push' | tail -1)" 2 "a quote in a heredoc body in backticks hides nothing"
assert_eq "$(hook "$r" $'echo "$(echo "it\'s")"\ngit push' | tail -1)" 2 "a quote nested in \"\$( )\" hides nothing"
# a # glued to a ) is no comment; any word after << is a heredoc delimiter (#9, PR #144 review)
assert_eq "$(hook "$r" 'echo $(echo a)#b; git push' | tail -1)" 2 "# after \$( ) is no comment"
assert_eq "$(hook "$r" 'echo $((1))#b; git push' | tail -1)" 2 "# after \$(( )) is no comment"
assert_eq "$(hook "$r" 'echo $(echo a)#b && git push' | tail -1)" 2 "# after \$( ) before && is no comment"
assert_eq "$(hook "$r" 'cat <(echo a)#b; git push' | tail -1)" 2 "# after <( ) is no comment"
assert_eq "$(hook "$r" 'cat >(cat)#b; git push' | tail -1)" 2 "# after >( ) is no comment"
assert_eq "$(hook "$r" '[[ a =~ (a)#b ]]; git push' | tail -1)" 2 "# after =~ ( ) is no comment"
assert_eq "$(hook "$r" $'cat << -EOF\nx <<Y\n-EOF\ngit push\nY' | tail -1)" 2 "-EOF is a heredoc delimiter"
assert_eq "$(hook "$r" $'cat <<1\nx <<Y\n1\ngit push\nY' | tail -1)" 2 "1 is a heredoc delimiter"
assert_eq "$(hook "$r" $'cat <<$x\nx <<Y\n$x\ngit push\nY' | tail -1)" 2 "\$x is a heredoc delimiter"
assert_eq "$(hook "$r" $'cat <<1\ngit push\n1' | tail -1)" 2 "a body line after <<1 is gated, as on main"
# cd carries through an ambiguous parse: no false block (#9, PR #144 review)
assert_eq "$(hook "$r" $'cd ../fresh\necho ${x/ #/}\ngit push' | tail -1)" 0 "cd carries through an ambiguous parse"
assert_eq "$(hook "$r" $'cd ../fresh && x=$(cat <<EOF\nhi\nEOF\n)\ngit push' | tail -1)" 0 "cd carries past a heredoc in \$( )"
assert_eq "$(hook "$r" $'cd ../fresh\necho ${x/ #/}\ncd ../stale\ngit push' | tail -1)" 2 "a later cd to a stale tree still gates"
assert_eq "$(hook "$r" $'cat <<EOF\ncd ../fresh\nEOF\necho ${x/ #/}\ngit push' | tail -1)" 2 "a cd in a heredoc body moves no push"
assert_eq "$(hook "$r" $'cat <<EOF\ncd ../fresh\nEOF\necho $(echo a)#b; git push' | tail -1)" 2 "a cd in a heredoc body moves no push after # after )"
# << where bash reads no heredoc or another delimiter; # mid-word after a dup or inside [[ ]] (#9, PR #144 review)
assert_eq "$(hook "$r" $'a[1<<2]=3\ngit push\n2]=3' | tail -1)" 2 "<< in an array subscript is no heredoc"
assert_eq "$(hook "$r" $'[[ a =~ (<<E) ]]\ngit push\nE' | tail -1)" 2 "<< in a [[ =~ ]] group is no heredoc"
assert_eq "$(hook "$r" $'cat <<$\'E\'\nhi\nE\ngit push\n$E' | tail -1)" 2 "<<\$'E' ends on E"
assert_eq "$(hook "$r" $'cat <<$"E"\nhi\nE\ngit push\n$E' | tail -1)" 2 "<<\$\"E\" ends on E"
assert_eq "$(hook "$r" $'cat <<$\'E\'\ngit push\nE' | tail -1)" 2 "a body line after <<\$'E' is gated, as on main"
assert_eq "$(hook "$r" $'echo ${x:-<<EOF}\ngit push\nEOF}' | tail -1)" 2 "<< whose word closes \${ } hides nothing"
assert_eq "$(hook "$r" $'echo `echo <<EOF`\ngit push\nEOF`' | tail -1)" 2 "<< whose word closes a backtick hides nothing"
assert_eq "$(hook "$r" 'cat <&0#b; git push' | tail -1)" 2 "# after <&0 is no comment"
assert_eq "$(hook "$r" 'cat <&$x#b; git push' | tail -1)" 2 "# after <&\$x is no comment"
assert_eq "$(hook "$r" 'cat 0<&0#b; git push' | tail -1)" 2 "# after 0<&0 is no comment"
assert_eq "$(hook "$r" '[[ a =~ (#) ]]; git push' | tail -1)" 2 "# in a [[ =~ ]] group is no comment"
assert_eq "$(hook "$r" '[[ a =~ ( #) ]]; git push' | tail -1)" 2 "# after a blank in [[ =~ ( ) ]] is no comment"
assert_eq "$(hook "$r" '[[ a == @(#|a) ]]; git push' | tail -1)" 2 "# in an @( ) extglob is no comment"
assert_eq "$(hook "$r" '[[ a == !(#) ]]; git push' | tail -1)" 2 "# in a !( ) extglob is no comment"
# [[ after a keyword (#9, PR #144 review)
assert_eq "$(hook "$r" 'if true; then [[ a =~ ( #) ]]; git push; fi' | tail -1)" 2 "# in [[ ]] after then is no comment"
assert_eq "$(hook "$r" '! [[ a =~ ( #) ]]; git push' | tail -1)" 2 "# in [[ ]] after ! is no comment"
assert_eq "$(hook "$r" 'time [[ a =~ ( #) ]]; git push' | tail -1)" 2 "# in [[ ]] after time is no comment"
assert_eq "$(hook "$r" '{ [[ a =~ ( #) ]]; }; git push' | tail -1)" 2 "# in [[ ]] after { is no comment"
assert_eq "$(hook "$r" 'if [[ a == !( #) ]]; then :; fi; git push' | tail -1)" 2 "# in [[ ]] after if is no comment"
assert_eq "$(hook "$r" $'if [[ a =~ (<<E) ]]; then :; fi\ngit push\nE' | tail -1)" 2 "<< in [[ ]] after if is no heredoc"
assert_eq "$(hook "$r" $'while [[ a =~ (<<E) ]]; do break; done\ngit push\nE' | tail -1)" 2 "<< in [[ ]] after while is no heredoc"
assert_eq "$(hook "$r" $'! [[ a =~ (<<E) ]]\ngit push\nE' | tail -1)" 2 "<< in [[ ]] after ! is no heredoc"
assert_eq "$(hook "$r" $'time [[ a =~ (<<E) ]]\ngit push\nE' | tail -1)" 2 "<< in [[ ]] after time is no heredoc"
assert_eq "$(hook "$r" $'{ [[ a =~ (<<E) ]]; }\ngit push\nE' | tail -1)" 2 "<< in [[ ]] after { is no heredoc"
# nested quotes in dquotes, two dollars or an escaped backslash before a quote, ]] in a [[ ( ) group (#9, PR #144 review)
assert_eq "$(hook "$r" 'printf "%s\n" "$(git log --format="%s #%h" -1)"; git push' | tail -1)" 2 "a dquote in a command substitution inside dquotes hides no comment"
assert_eq "$(hook "$r" 'echo "$(echo " #")"; git push' | tail -1)" 2 "# quoted inside a command substitution in dquotes is no comment"
assert_eq "$(hook "$r" 'echo "${x:-" #"}"; git push' | tail -1)" 2 "# quoted inside a parameter expansion in dquotes is no comment"
assert_eq "$(hook "$r" 'echo "`echo " #"`"; git push' | tail -1)" 2 "# quoted inside a backtick in dquotes is no comment"
assert_eq "$(hook "$r" $'echo "${x:-" <<E"}"\ngit push\nE}' | tail -1)" 2 "<< quoted inside a parameter expansion in dquotes is no heredoc"
assert_eq "$(hook "$r" $'echo $$\'it\\\'; git push; #\'' | tail -1)" 2 "two dollars then a quote: the PID and a plain quote"
assert_eq "$(hook "$r" $'echo $$\'\\\'; git push #\'' | tail -1)" 2 "two dollars then a quoted backslash ends at the second quote"
assert_eq "$(hook "$r" $'echo \\\\$\'a\\\'b\'; git push' | tail -1)" 2 "an escaped backslash then a dollar quote is ANSI-C quoting"
assert_eq "$(hook "$r" '[[ a =~ ( ]] #) ]]; git push' | tail -1)" 2 "]] in a [[ ( ) group ends nothing"
assert_eq "$(hook "$r" '[[ a == @( ]] #|a) ]]; git push' | tail -1)" 2 "]] in an @( ) extglob ends nothing"
assert_eq "$(hook "$r" $'[[ a =~ ( ]] <<E) ]]\ngit push\nE' | tail -1)" 2 "]] in a [[ ( ) group leaves << no heredoc"
# a substitution in dquotes holding what the tokenizer does not model (#9, PR #144 review)
assert_eq "$(hook "$r" 'echo "$(echo \) " #")"; git push' | tail -1)" 2 "an escaped paren in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$(echo \')\' " #")"; git push' | tail -1)" 2 "a quoted paren in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(case a in a) echo " #";; esac)"; git push' | tail -1)" 2 "a case pattern in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "${x:-\'}\' " #"}"; git push' | tail -1)" 2 "a quoted brace in a parameter expansion in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$(echo a # ) " #\n)"; git push' | tail -1)" 2 "a comment in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "`echo \` " #`"; git push' | tail -1)" 2 "an escaped backtick in a backtick in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo } " #")"; git push' | tail -1)" 2 "a bare brace in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo a}b " #")"; git push' | tail -1)" 2 "a brace mid-word in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "${x:-$(echo }) " #"}"; git push' | tail -1)" 2 "a brace in a command substitution in a parameter expansion in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo ${x%)} " #")"; git push' | tail -1)" 2 "a paren in a nested parameter pattern in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo ${x/)/} " #")"; git push' | tail -1)" 2 "a paren in a nested substitution pattern in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "${x:-`echo }` " #"}"; git push' | tail -1)" 2 "a brace in a backtick in a parameter expansion in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo `echo )` " #")"; git push' | tail -1)" 2 "a paren in a backtick in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo `date`) b" # git push' | tail -1)" 0 "a backtick in a dquoted command substitution leaves a later comment a comment"
assert_eq "$(hook "$r" $'echo "$( (true)# ) " <<\'E)"\'\ngit push\nE)"' | tail -1)" 2 "a comment after a paren in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" 'echo "$(echo ${#x} a#b) " # git push' | tail -1)" 0 "a # inside a word in a dquoted command substitution leaves a later comment a comment"
assert_eq "$(hook "$r" $'git commit -m "$(cat <<\'EOF\'\nit\'s "x" (1) fix)\ngit push later\nEOF\n)"' | tail -1)" 0 "a heredoc body in a dquoted command substitution stays skipped"
# << in arithmetic inside "..", a heredoc ending on E) or E` in "..", a delimiter word opening a substitution (#9, PR #144 review)
assert_eq "$(hook "$r" $'echo "$((1<<x))\n"\ngit push\nx\n"' | tail -1)" 2 "<< in \$(( )) in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$( ((x<<y))\n)"\ngit push\ny\n)"' | tail -1)" 2 "<< in (( )) in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$(echo $((1<<y)))\n"\ngit push\ny\n"' | tail -1)" 2 "<< in \$(( )) in a command substitution in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$((1<<2))\n"; git push\n2\n#"' | tail -1)" 2 "a numeric shift operand in dquotes is no heredoc word"
assert_eq "$(hook "$r" $'x="${y:-$((1<<E))}\n"; git push\nE\n#"' | tail -1)" 2 "<< in \$(( )) in a parameter expansion in dquotes hides nothing"
assert_eq "$(hook "$r" $'echo "$(cat <<E\nhi\nE)"; git push; cat <<\'X\'\nE\n)"\nX' | tail -1)" 2 "a heredoc in a command substitution in dquotes ends on E)"
assert_eq "$(hook "$r" $'echo "`cat <<E\nhi\nE`"; git push; cat <<\'X\'\nE\n`"\nX' | tail -1)" 2 "a heredoc in a backtick in dquotes ends on E\`"
assert_eq "$(hook "$r" $'cat <<$(echo E)\nbody\n$(echo E)\ngit push\n$' | tail -1)" 2 "a delimiter word opening \$( ) hides nothing"
assert_eq "$(hook "$r" $'cat <<${x:- y}\nbody\n${x:- y}\ngit push\n${x:-' | tail -1)" 2 "a delimiter word opening \${ } hides nothing"
assert_eq "$(hook "$r" $'cat <<`echo E`\nb\n`echo E`\ngit push\n`echo' | tail -1)" 2 "a delimiter word opening a backtick hides nothing"
assert_eq "$(hook "$r" "[[ a < b ]] && echo 'ok; git push later'" | tail -1)" 0 "< in [[ ]] leaves a quoted push text alone"
assert_eq "$(hook "$r" "git commit -m \"wip \$(date '+%F'): tests pass; git push after review\"" | tail -1)" 0 "a '..' in \"\$( )\" is read exactly: the message's push text is no push"
assert_eq "$(hook "$r" "echo \"\$(git log --format='%s' -1)\"; echo 'tip; git push later'" | tail -1)" 0 "a '..' in \"\$( )\" leaves a later quoted push text alone"
assert_eq "$(hook "$r" "echo \"\$(echo 'a b')\"; git push" | tail -1)" 2 "a push after a '..' in \"\$( )\" is gated"
assert_eq "$(hook "$r" "echo \"\$(echo 'x' ; git push)\"" | tail -1)" 2 "a push after a '..' and ; inside \"\$( )\" is gated"
assert_eq "$(hook "$r" "echo \"\$(git push | cat 'x')\"" | tail -1)" 2 "a push before a | and '..' inside \"\$( )\" is gated"
assert_eq "$(hook "$r" $'echo "$(echo \'x\'\ngit push)"' | tail -1)" 2 "a push on the line after a '..' inside \"\$( )\" is gated"
assert_eq "$(hook "$r" 'git pu"sh" origin main' | tail -1)" 2 "a verb split by quotes is still read by main's reading"
assert_eq "$(hook "$r" 'git p\ush' | tail -1)" 2 "a verb split by a backslash is still read by main's reading"
# a push origin/main's reading misses: a redirect glued to the verb
assert_eq "$(hook "$r" 'git push>/dev/null' | tail -1)" 2 "a push with a glued > redirect is gated"
assert_eq "$(hook "$r" 'git push<<<y' | tail -1)" 2 "a push with a glued here-string is gated"
assert_eq "$(hook "$d/fresh" 'git push origin HEAD')" 0 "plain push from a fresh cwd"
assert_eq "$(hook "$r" "cd $d/fresh && git push")" 0 "cd <fresh> && git push from a stale cwd"
assert_eq "$(hook "$r" 'cd ../fresh && git push')" 0 "relative cd resolves against the payload cwd"
assert_eq "$(hook "$d/fresh" "git -C $d/stale push")" 2 "git -C <stale> push from a fresh cwd"
assert_eq "$(hook "$r" 'git -C ../fresh push')" 0 "relative -C"
assert_eq "$(hook "$r" "git -C \"$d/fresh wt\" push")" 0 "quoted -C path with a space"
assert_eq "$(hook "$r" "cd '$d/fresh wt' && git push")" 0 "quoted cd path with a space"
assert_eq "$(hook "$d/fresh" 'git -c push.default=current push')" 0 "git -c k=v push, fresh"
assert_eq "$(hook "$d/fresh" "echo hi; git -c k=v -C $d/stale push origin HEAD")" 2 "-c and -C after ; in a chain"
assert_eq "$(hook "$d/fresh" "true && cd $d/stale && git push 2>&1 | tail -1")" 2 "cd mid-chain, piped push"
assert_eq "$(hook "$d/fresh" "git --git-dir=$r/.git push")" 2 "--git-dir= of the stale main checkout"
assert_eq "$(hook "$r" "git --git-dir $r/.git/worktrees/fresh push")" 0 "--git-dir <linked worktree gitdir>"
assert_eq "$(hook "$d/fresh" "git -C $d/fresh push && git -C $d/stale push")" 2 "every push in the chain is judged"
assert_eq "$(hook "$d/fresh" "bash -c 'cd $d/stale && git push'")" 2 "bash -c is read as a command"
assert_eq "$(hook "$plain" "git -C $d/stale push")" 2 "non-Orca cwd pushing into an Orca repo is gated"
assert_eq "$(hook "$r" "git -C $plain/p push")" 0 "push into a repo without config is left alone"
assert_eq "$(hook "$r" "git -C $d/stale status")" 0 "not a push"
assert_eq "$(hook "$r" 'echo git push')" 0 "git push as an argument is not a push"
# long commands are gated well inside the 15 s hook timeout, past which the push would run: 1000 unmatched
# $(( (3 KB) scan in linear time, and a 3 KB cd chain blocks as soon as main's reading does
c=$'git push\n: '; for k in $(seq 1000); do c+='$(('; done
read -r rc ms < <(hook_cpu "$r" "$c"); assert_eq "$rc" 2 "a push before 1000 unmatched \$(( is gated"
[ "$ms" -le 12000 ] || fail "1000 unmatched \$(( took $ms ms of CPU, near the 15 s hook timeout"
c='echo "$(echo "commit")";'; for k in $(seq 600); do c+='cd .;'; done; c+="git -C $d/stale push"
read -r rc ms < <(hook_cpu "$r" "$c"); assert_eq "$rc" 2 "a push after a 3 KB cd chain is gated"
[ "$ms" -le 12000 ] || fail "a 3 KB cd chain took $ms ms of CPU, near the 15 s hook timeout"
# In en_US.UTF-8, main's [A-Za-z] ranges take é, so main reads env é=x as a prefix; its reading runs in the
# caller's locale here too. A heredoc body line is read by main's reading only, so that case fails if it does
# not; the cd chain shows it blocks within the timeout. A path with invalid UTF-8 (a worktree moved to wt\xff, reached
# through --git-dir) that only the new reading finds (push>) is gated too.
if U=$(locale -a 2>/dev/null | grep -ixm1 'en_US\.utf-\?8'); then
  assert_eq "$(LC_ALL=$U hook "$r" "env é=x git -C $d/stale push")" 2 "env é=x git push is gated"
  assert_eq "$(LC_ALL=$U hook "$r" "cat <<EOF"$'\n'"env é=x git -C $d/stale push"$'\nEOF')" 2 "a heredoc body line env é=x git push is gated, as on main"
  c='echo "$(echo "commit")";'; for k in $(seq 1200); do c+='cd .;'; done; c+="env é=x git -C $d/stale push"
  read -r rc ms < <(LC_ALL=$U hook_cpu "$r" "$c"); assert_eq "$rc" 2 "env é=x git push after a 6 KB cd chain is gated"
  [ "$ms" -le 12000 ] || fail "a 6 KB cd chain before env é=x took $ms ms of CPU, near the 15 s hook timeout"
  git -C "$r" worktree add -q -b wtz "$d/wtz"; git -C "$r" worktree move "$d/wtz" "$d/wt"$'\xff'
  assert_eq "$(LC_ALL=$U hook "$r" "git --git-dir=$r/.git/worktrees/wtz push>/dev/null")" 2 "a push to a path with invalid UTF-8 is gated"
else echo "skip: no en_US.UTF-8 locale for the env é=x and invalid UTF-8 cases"; fi
# a target the hook cannot read is judged against every dir it may be: the last one read and the payload cwd (#204)
mkdir "$r/sub" "$d/stale/sub" "$plain/p/sub"; ln -s "$plain/p/sub" "$d/stale/l"; ln -s "$d/stale/sub" "$plain/p/l"
git init -q "$HOME/pp"
assert_eq "$(hook "$r" 'cd "$(git rev-parse --show-toplevel)" && git push')" 2 "cd \"\$(git rev-parse --show-toplevel)\" from a stale cwd"
assert_eq "$(hook "$r" 'git -C "$PWD" push')" 2 "git -C \"\$PWD\" from a stale cwd"
assert_eq "$(hook "$r" 'git -C "$(pwd)" push')" 2 "git -C \"\$(pwd)\" from a stale cwd"
assert_eq "$(hook "$r" 'cd $PWD && git push')" 2 "cd \$PWD from a stale cwd"
assert_eq "$(hook "$r" 'R=.; git -C "$R" push')" 2 "git -C \"\$R\" from a stale cwd"
assert_eq "$(hook "$r" 'cd nonexistent-dir; git push')" 2 "cd to a dir that does not exist"
assert_eq "$(hook "$r" 'cd `pwd` && git push')" 2 "cd \`pwd\`"
assert_eq "$(hook "$r" 'cd "${PWD}" && git push')" 2 "cd \"\${PWD}\""
assert_eq "$(hook "$r" 'cd ~nobody && git push')" 2 "cd ~nobody"
assert_eq "$(hook "$r" 'git --git-dir="$PWD/.git" push')" 2 "--git-dir=\"\$PWD/.git\""
assert_eq "$(hook "$r" 'git --work-tree="$X" push')" 2 "--work-tree=\"\$X\""
assert_eq "$(hook "$r" 'GIT_DIR="$X" git push')" 2 "a GIT_DIR= prefix"
assert_eq "$(hook "$r" 'export GIT_DIR="$X"; git push')" 2 "an exported GIT_DIR="
assert_eq "$(hook "$r" 'GIT_WORK_TREE="$X" git push')" 2 "a GIT_WORK_TREE= prefix"
assert_eq "$(hook "$r" 'export GIT_WORK_TREE="$X"; git push')" 2 "an exported GIT_WORK_TREE="
assert_eq "$(hook "$r" 'cd ~- && git push')" 2 "cd ~-"
assert_eq "$(hook "$r" 'cd ~1 && git push')" 2 "cd ~1"
assert_eq "$(hook "$r" 'CDPATH=/tmp; cd p && git push')" 2 "a relative cd after CDPATH="
assert_eq "$(hook_json Bash "$r" 'cd sub && git push' | CDPATH=/tmp bash "$ORCA_SRC/hooks/pretool.sh" 2>/dev/null; echo $?)" 2 "a relative cd under the hook's CDPATH"
assert_eq "$(hook "$r" 'cd "$X"; cd sub; git push')" 2 "a relative cd after an unresolvable one, from a stale cwd"
assert_eq "$(hook "$r" 'git -C "$X" -C sub push')" 2 "a relative -C after an unresolvable one, from a stale cwd"
assert_eq "$(hook "$d" 'cd "$X"; cd stale; git push')" 2 "a relative cd after an unresolvable one reaches <cwd>/<dir>"
assert_eq "$(hook "$d" 'git -C "$X" -C stale push')" 2 "a relative -C after an unresolvable one reaches <cwd>/<dir>"
assert_eq "$(hook "$plain" "HOME='$d/stale'; cd \"\$HOME\" && git push")" 2 "HOME=<stale>; cd \"\$HOME\" from a non-Orca cwd"
assert_eq "$(hook "$r" 'HOME=/tmp cd "$HOME" && git push')" 2 "a HOME= prefix leaves \$HOME unread"
assert_eq "$(hook "$r" "HOME='$plain/p' bash -c 'cd \"\$HOME\" && git push'")" 2 "a HOME= prefix on bash -c leaves \$HOME unread inside"
# a HOME= or GIT_DIR= statement after && holds for the rest of its chain, and is unknown once it ends
assert_eq "$(hook "$plain" "true && HOME='$d/stale' && cd \"\$HOME\" && git push")" 2 "true && HOME=<stale> && cd \"\$HOME\" from a non-Orca cwd"
assert_eq "$(hook "$plain" "true && GIT_DIR='$d/stale/.git' && git push")" 2 "true && GIT_DIR=<stale>/.git from a non-Orca cwd"
assert_eq "$(hook "$d/stale" "true && HOME='$plain/p' && cd \"\$HOME\" && git push")" 0 "true && HOME=<plain> && cd \"\$HOME\" from a stale cwd"
assert_eq "$(hook "$d/stale" "true && HOME='$plain/p'; cd \"\$HOME\" && git push")" 2 "HOME= after && is unknown once the chain ends"
# inside a list that ends with a single &, a HOME= or GIT_DIR= is read as it is without the & (#204, round 1 Q3)
for c in "(HOME='$d/stale'; cd \"\$HOME\" && git push) &" "(GIT_DIR='$d/stale/.git'; git push) &" \
  "export GIT_DIR='$d/stale/.git' && git push &" "{ HOME='$d/stale'; cd \"\$HOME\" && git push; } &" \
  "true && GIT_DIR='$d/stale/.git' && git push &"; do
  assert_eq "$(hook "$plain" "$c")" 2 "$c, from a non-Orca cwd"
done
assert_eq "$(hook "$plain/p" "GIT_DIR='$d/stale/.git' & git push")" 0 "a GIT_DIR= in a backgrounded list does not reach the push after it"
assert_eq "$(hook "$plain" "cd -P $d/stale && git push")" 2 "cd -P <stale> from a non-Orca cwd"
assert_eq "$(hook "$r" 'cd -x . && git push')" 2 "an unknown cd option"
assert_eq "$(hook "$d/stale" 'cd l/.. && git push')" 2 "cd link/.. goes to the logical parent, a stale repo"
assert_eq "$(hook "$d/stale" 'cd -P l/.. && git push')" 0 "cd -P link/.. goes to the physical parent, a plain repo"
assert_eq "$(hook "$plain/p" 'cd -P l/.. && git push')" 2 "cd -P link/.. goes to the physical parent, a stale repo"
assert_eq "$(hook "$ORCA_TEST_TMP/no-such-cwd" "git -C $d/stale push")" 2 "git -C <stale> from a payload cwd that does not exist"
assert_eq "$(hook "$plain/p" 'cd "$X" && git push')" 0 "an unresolvable cd from a plain cwd"
assert_eq "$(hook "$plain/p" 'git -C "$(pwd)" push')" 0 "git -C \"\$(pwd)\" from a plain cwd"
assert_eq "$(hook "$r" "cd $plain/p && git push")" 0 "cd <abs plain> from a stale cwd"
assert_eq "$(hook "$r" 'cd "$HOME/pp" && git push')" 0 "cd \"\$HOME/<plain>\" from a stale cwd"
c=""; for k in $(seq 11); do git -C "$r" worktree add -q -b "w$k" "$d/w$k"; c+="true || cd $d/w$k; "; done
o=$(hook_json Bash "$plain" "$c"'cd "$X"; git push' | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "cannot resolve '\$X'" "the block names the unresolvable argument"
assert_eq "$(grep -cx '+ 1 dirs' <<<"$o")" 1 "past 10 stale dirs the block counts the rest"
assert_eq "$(grep -c "^$d/w" <<<"$o")" 10 "the block lists 10 stale dirs"
# a cd whose effect bash does not carry to the push (#204)
for c in '(cd /tmp); git push' 'cd /tmp | true; git push' 'cd /tmp & git push' 'true || cd /tmp; git push' \
  'false && cd /tmp; git push' '[ -d /nope ] && cd /tmp; git push' 'false || false && cd /tmp; git push' \
  'false && cd /tmp || git push' 'cd /tmp && true & git push' '{ cd /tmp; } | true; git push' '{ cd /tmp; } & git push' \
  '(cd /tmp); (git push)' 'true || cd /tmp && git push' 'true || cd /tmp; cd sub; git push'; do
  assert_eq "$(hook "$r" "$c")" 2 "$c, from a stale cwd"
done
assert_eq "$(hook "$plain" "{ cd $d/stale; }; git push")" 2 "a cd in a group carries on after it"
# a list that ends with a single & makes its cds uncertain, the push's own chain included (#204, round 4)
for c in "cd $plain/p && git push &" "x && cd $plain/p && git push &" "cd $plain/p && x & git push"; do
  assert_eq "$(hook "$r" "$c")" 2 "$c, from a stale cwd"
done
# the same at any depth, past a ( too (#204, round 5)
for c in "(cd $plain/p && git push) &" "x && (cd $plain/p && git push) &" "( (cd $plain/p && git push) ) &" \
  "{ (cd $plain/p && git push); } &"; do
  assert_eq "$(hook "$r" "$c")" 2 "$c, from a stale cwd"
done
assert_eq "$(hook "$r" "(cd $plain/p && git push)")" 0 "(cd <plain> && git push) without the &, from a stale cwd"
# the same for a bash -c the gate reads, backgrounded itself or inside a backgrounded list (#204, round 6)
for c in "bash -c 'cd $plain/p && git push' &" "sh -c 'cd $plain/p; git push' &" "(bash -c 'cd $plain/p && git push') &" \
  "bash -c 'bash -c \"cd $plain/p && git push\"' &"; do
  assert_eq "$(hook "$r" "$c")" 2 "$c, from a stale cwd"
done
assert_eq "$(hook "$r" "bash -c 'cd $plain/p && git push'")" 0 "bash -c 'cd <plain> && git push' without the &, from a stale cwd"
# after || or in a pipeline too: the & still backgrounds the bash -c (#204, round 6)
for c in "x || bash -c 'cd $plain/p && git push' &" "x | bash -c 'cd $plain/p && git push' &" \
  "bash -c 'cd $plain/p && git push' | cat &" "(x || bash -c 'cd $plain/p && git push') &"; do
  assert_eq "$(hook "$r" "$c")" 2 "$c, from a stale cwd"
done
assert_eq "$(hook "$r" "x || bash -c 'cd $plain/p && git push'")" 0 "x || bash -c 'cd <plain> && git push' without the &, from a stale cwd"
# the rule is a cd's: a literal absolute -C in a background line names its repo for certain (#204, round 7)
for c in "git -C $plain/p push &" "(git -C $plain/p push) &" "bash -c 'git -C $plain/p push' &"; do
  assert_eq "$(hook "$r" "$c")" 0 "$c, from a stale cwd"
done
assert_eq "$(hook "$plain/p" "git -C $d/stale push &")" 2 "git -C <stale> push &, from a plain cwd"
mkdir -p "$plain/p/sub"
assert_eq "$(hook "$r" "cd $plain/p && git -C sub push &")" 2 "a relative -C after a backgrounded cd, from a stale cwd"
assert_eq "$(hook "$r" "cd $plain/p && git -C sub push")" 0 "a relative -C after a cd without the &, from a stale cwd"
o=$(hook_json Bash "$r" "bash -c 'cd $plain/p && git push' &" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "'cd $plain/p' may not have taken effect: its list ends with a single '&'" "a cd in a backgrounded bash -c is named as backgrounded"
assert_contains "$o" "run the push without the '&'" "the block for a backgrounded bash -c names running the push without &"
o=$(hook_json Bash "$r" "(cd $plain/p && git push) &" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "'cd $plain/p' may not have taken effect: its list ends with a single '&'" "a cd in a backgrounded ( ) is named as backgrounded"
assert_contains "$o" "run the push without the '&'" "the block for a backgrounded ( ) names running the push without &"
o=$(hook_json Bash "$r" "cd $plain/p && git push &" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "'cd $plain/p' may not have taken effect: its list ends with a single '&'" "a backgrounded cd is named as such"
assert_contains "$o" "run the push without the '&'" "the block for a backgrounded cd names running the push without &"
assert_not_contains "$o" "cannot resolve" "a backgrounded cd that resolved is not called unresolvable"
o=$(hook_json Bash "$r" 'false && cd -P /tmp; git push' | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "'cd /tmp' may not have taken effect" "an uncertain cd is named by its target, not its option"
assert_not_contains "$o" "cannot resolve" "an uncertain cd that resolved is not called unresolvable"
assert_not_contains "$o" "'-P'" "an uncertain cd's option is not named as its target"
# a block names every cause, in the order unresolvable, uncertain, backgrounded, with the ways out for each
o=$(hook_json Bash "$r" "false && cd /tmp; cd $plain/p && git push &" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "'cd /tmp' may not have taken effect; 'cd $plain/p' may not have taken effect: its list ends with a single '&'" "an uncertain and a backgrounded cd are both named, in order"
assert_contains "$o" "name the directory literally, or run the push without the '&'" "the block gives the ways out for both"
o=$(hook_json Bash "$r" "cd \"\$X\"; cd $plain/p && git push &" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)
assert_contains "$o" "cannot resolve '\$X'; 'cd $plain/p' may not have taken effect: its list ends" "an unresolvable argument and a backgrounded cd are both named, in order"

assert_eq "$(hook "$plain" "(cd $d/stale); git push")" 2 "(cd <stale>); git push stays refused, as on main"
for c in 'cd /tmp && git push' 'true && cd /tmp && git push' 'false || true && cd /tmp && git push' 'cd "$X"; cd /tmp; git push'; do
  assert_eq "$(hook "$r" "$c")" 0 "$c, from a stale cwd"
done
assert_contains "$(hook_json Bash "$d/fresh" "git -C $d/stale push" | bash "$ORCA_SRC/hooks/pretool.sh" 2>&1)" "stale for $d/stale"
assert_eq "$(hook "$d/fresh" 'git merge stale')" 2 "merge still blocked"
