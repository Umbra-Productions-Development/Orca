#!/usr/bin/env bash
# PreToolUse. Active only where <repo>/.orca/config.json exists: the repo a push, commit or edited file acts on,
# else the session cwd's. Exit 2 blocks; stderr reaches the session.
# Bash: push gate, merge block, commit-report, rebase and code-graph advice, then tool advice (Bash that
# reads, searches or writes files the Read/Grep/Glob/Write/Edit tools cover; once per session per kind).
set -uo pipefail
in=$(cat)
# orca-lc reads identity by session id; the payload's is authoritative, after /clear too.
export CLAUDE_SESSION_ID; CLAUDE_SESSION_ID=$(jq -r '.session_id // empty' <<<"$in")
tool=$(jq -r '.tool_name' <<<"$in")
# A payload cwd that does not exist skips every check, except a Bash command's push and commit targets: those
# are read from the cwd as given (a relative one resolves nowhere, as git's own would), and no repo is the cwd's.
cwd=$(jq -r '.cwd // empty' <<<"$in"); nocwd=""
if cd "${cwd:-.}" 2>/dev/null; then cwd=$PWD; else [ "$tool" = Bash ] || exit 0; nocwd=1; fi
tail_msg="If this block was unexpected, record it: /discover"
block() { echo "orca-lc: $1. $tail_msg" >&2; exit 2; }
advise() { jq -n --arg m "$1" '{systemMessage:$m, hookSpecificOutput:{hookEventName:"PreToolUse", additionalContext:$m}}'; exit 0; }
# Absolute, symlink-free form of a path whose tail may not exist yet, walked left to right as mkdir -p would: each
# existing directory is resolved through cd -P, so a symlink after a missing dir and ".." is still followed; a missing
# one is kept as written, and ".." drops the last component. readlink -f fails past one missing part; BSD has no -m.
# The result goes to $ap, not stdout: $(...) would strip a trailing newline from the last name.
# Reads ".." physically, after any link before it: use it to compare directories, as the leak scan does. For
# the path an edit names use textpath first, as the test lock does, so no ".." is left for abspath to read.
# A non-empty $2 (Windows) also takes a drive (C:/) or UNC (//host) root as absolute.
abspath() { local p="$1" c d; ap=""
  case "$p" in /*) d=/;; *) d=$(pwd -P);; esac
  if [ -n "${2:-}" ]; then case "$p" in
    # The drive root itself goes through cd -P too, so a file right under it reads /c/x.sh as in Git Bash.
    [A-Za-z]:/*) d=${p:0:2}; p=${p:3}
      [ -d "$d/" ] && { d=$(CDPATH='' cd -P -- "$d/" 2>/dev/null && pwd -P) || return 1; };;
    //?*) p=${p#//}; d=//${p%%/*}; case "$p" in */*) p=${p#*/};; *) p="";; esac;;
  esac; fi
  while [ -n "$p" ]; do
    c=${p%%/*}; if [ "$c" = "$p" ]; then p=""; else p=${p#*/}; fi
    case "$c" in ""|.) ;; ..) d=${d%/*}; d=${d:-/};; *) d="${d%/}/$c";; esac
    # The trailing x keeps a name ending in a newline whole; $(...) would strip it. cd's error would echo the path.
    [ -d "$d" ] && { d=$(CDPATH='' cd -P -- "$d" 2>/dev/null && pwd -P && echo x) || return 1; d=${d%$'\n'x}; }
  done
  ap=$d
}
# Top of the repo holding $1 when it carries .orca/config.json, else nothing.
orca_root() { local r; r=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) && [ -f "$r/.orca/config.json" ] && echo "$r"; }
# textpath <path with / separators>: . and .. collapsed as text (like Node's path.resolve), links not
# followed. Keeps a leading /, // (UNC) or drive (C:/); .. above the root stays at the root.
# Reads ".." as text, the way Claude Code resolves a file_path before it follows any link: use it for the
# path an edit names, then abspath for its physical form. For comparing directories use abspath alone.
textpath() {
  local s=$1 pre="" c out=() parts=() IFS=/
  case "$s" in //*) pre=//;; /*) pre=/;; [A-Za-z]:/*) pre=${s:0:3};; esac
  read -rd '' -a parts < <(printf %s "${s#"$pre"}") || true
  for c in "${parts[@]}"; do
    case "$c" in ""|.) ;; ..) [ ${#out[@]} -gt 0 ] && unset 'out[${#out[@]}-1]';; *) out+=("$c");; esac
  done
  echo "$pre${out[*]}"
}
# shellcheck disable=SC2088 # "~" is matched literally on purpose; $HOME is what it is replaced with
absdir() { case "$2" in /*) echo "$2";; "~") echo "$HOME";; "~/"*) echo "$HOME/${2#"~/"}";; *) echo "$1/$2";; esac; }

# read_target <kind> <base> <cands> [<word>...]: one cd, -C, --git-dir or --work-tree target (kind cd, C, gitdir
# or worktree; for cd the words after it), read as bash and git read it from the dir <base>, with the
# candidates <cands> (newline-joined; not empty when <base> is not known for certain). The one place the new
# push reading reads a target; absdir stays main's. ORCA-230 adds the Windows forms here. Sets RT_DIR to the
# dir, or leaves it empty and sets RT_UNRES to the argument when it cannot be read (for cd, RT_OP its operand), with RT_ADD the dirs that
# exist among those it names from <base> and from each candidate. Unreadable: a cd option other than -L -P -e
# -@ and --, cd -, a $ or backtick left once $PWD ${PWD} ~+ $HOME ${HOME} and ~ are expanded, a glob or brace
# character, another ~ form, a relative cd (not . .. ./ ../) under CDPATH, a cd or -C dir that does not
# exist, and a relative or $PWD target from an uncertain dir. cd reads .. logically unless -P is given; -C,
# --git-dir and --work-tree read it physically, as git does. A HOME= prefix on the cd (RT_HP 1, RT_PH its value)
# and a CDPATH= one (RT_PC) come from the caller.
read_target() {
  local kind=$1 base=$2 cands=$3 a="" w p="" op=0 c; shift 3; RT_DIR="" RT_UNRES="" RT_ADD="" RT_OP=""
  if [ "$kind" = cd ]; then
    while [ $# -gt 0 ]; do w=$1; shift
      case $w in
        --) [ $# -gt 0 ] && { a=$1; op=1; }; break;;
        -) RT_UNRES=-; return;;
        -*) [[ $w =~ ^-[LPe@]+$ ]] || { RT_UNRES=$w; return; }
          w=${w//[!LP]/}; if [ "${w: -1}" = P ]; then p=1; elif [ -n "$w" ]; then p=""; fi;;
        *) a=$w; op=1; break;;
      esac
    done
    # no operand: cd goes to $HOME, a HOME= prefix's value included
    if [ "$op" = 0 ]; then if [ "${RT_HP:-0}" = 1 ]; then a=$RT_PH; else a='~'; fi; fi
    RT_OP=$a
  else a=${1:-}; fi
  _rt_exp "$a" "$base" || { RT_UNRES=$a; return; }
  if [[ $RT_T == *[\$\`\*\?\[\{]* || $RT_T == '~'* ]]; then RT_UNRES=$a; return; fi
  if [ "$kind" = cd ]; then case $RT_T in /*|.|..|./*|../*) ;; *) _rt_cdpath && { RT_UNRES=$a; return; };; esac; fi
  if [ -n "$cands" ] && { [ "${RT_T:0:1}" != / ] || [ "$RT_UP" = 1 ]; }; then
    while IFS= read -r c; do
      [ -n "$c" ] && _rt_exp "$a" "$c" && _rt_path "$RT_T" "$c" && _sadd RT_ADD "$RP"
    done <<<"$base"$'\n'"$cands"
    RT_UNRES=$a; return
  fi
  if _rt_path "$RT_T" "$base"; then RT_DIR=$RP; else RT_UNRES=$a; fi
}
# _rt_exp <arg> <dir>: RT_T, <arg> with $HOME ${HOME} ~ ~/ and $PWD ${PWD} ~+ ~+/ expanded, the current dir
# <dir>; RT_UP 1 when that dir was used. Status 1 when a value used cannot be known: HOME set by a prefix
# (bash expands the old one), or a tracked HOME=/PWD= _rt_val cannot read.
# shellcheck disable=SC2088 # "~" is matched literally on purpose, as in absdir
_rt_exp() { local s=$1 h="" pw=""; RT_T="" RT_UP=0
  if [[ $s == '~' || $s == '~/'* || $s =~ \$(\{HOME\}|HOME([^A-Za-z0-9_]|$)) ]]; then
    [ "${RT_HP:-0}" = 0 ] || return 1
    _rt_val HOME; case $? in 0) h=$RV;; 1) return 1;; *) h=${HOME:-};; esac
    case $s in '~') s=$h;; '~/'*) s=$h/${s#'~/'};; esac
    _rt_sub "$s" HOME "$h"; s=$RS_OUT
  fi
  if [[ $s == '~+' || $s == '~+/'* || $s =~ \$(\{PWD\}|PWD([^A-Za-z0-9_]|$)) ]]; then
    _rt_val PWD; case $? in 0) pw=$RV;; 1) return 1;; *) pw=$2; RT_UP=1;; esac
    case $s in '~+') s=$pw;; '~+/'*) s=$pw/${s#'~+/'};; esac
    _rt_sub "$s" PWD "$pw"; s=$RS_OUT
  fi
  RT_T=$s; }
# _rt_sub <text> <NAME> <value>: RS_OUT, <text> with each ${NAME}, and each $NAME not followed by a name
# character, replaced by <value>.
_rt_sub() { local s=$1 o="" r x="\$$2"; s=${s//"\${$2}"/$3}
  while [[ $s == *"$x"* ]]; do o+=${s%%"$x"*}; r=${s#*"$x"}
    if [[ $r == [A-Za-z0-9_]* ]]; then o+=$x; else o+=$3; fi; s=$r; done
  RS_OUT=$o$s; }
# _rt_val <NAME>: RV, the value of a NAME= the command set before (TV_<NAME>: empty when none, u when it cannot
# be known, v<frame id>:<value>). Status 2 when none, 1 when unknown or set in a frame (subshell, group) that
# is not open here, 0 otherwise.
_rt_val() { local t=TV_$1 x y; t=${!t:-}; RV=""
  case $t in "") return 2;; u) return 1;; esac
  x=${t%%:*}; x=${x#v}; RV=${t#*:}
  for ((y=${lv:-0}; y>=0; y--)); do [ "${FI[y]:-0}" = "$x" ] && return 0; done; return 1; }
# _rt_cdpath: CDPATH is set for this cd: by a prefix, by the command before, or in the hook's environment.
_rt_cdpath() { [ -n "${RT_PC:-}" ] && return 0
  _rt_val CDPATH; case $? in 0) [ -n "$RV" ];; 1) return 0;; *) [ -n "${CDPATH:-}" ];; esac; }
# _rt_path <path> <dir>: RP, <path> joined to <dir> when relative and read as read_target's kind reads it
# (_lnorm logical, abspath physical). Status 1 when a cd or -C dir does not exist.
_rt_path() { local x=$1; [ "${x:0:1}" = / ] || x=$2/$x
  if [ "$kind" = cd ] && [ -z "$p" ]; then _lnorm "$x"; RP=$LN
  elif abspath "$x"; then RP=$ap; else RP=$x; fi
  case $kind in cd|C) [ -d "$RP" ];; esac; }
# _lnorm <abs path>: LN, the path with . and .. collapsed as text, as bash's cd does without -P.
_lnorm() { local s=${1#/} c o=""
  while :; do c=${s%%/*}
    case $c in ""|.) ;; ..) o=${o%/*};; *) o+=/$c;; esac
    [ "$c" = "$s" ] && break; s=${s#*/}; done
  LN=${o:-/}; }

# The sleep rule.
SLEEP='(^|[^[:alnum:]_-])sleep[[:space:]]+[0-9.]'
# What may stand before a loop keyword: the start, a separator or brace (a newline is flattened to ';'), or then/do/else.
LOOP_AT='(^|[;&|({][[:space:]]*|[;&|({[:space:]](then|do|else)[[:space:]]+)'
# mask <text>: the text with each quoted string (quotes included), each comment (a # starting a word, to the end of
# its line) and each heredoc body replaced by x's, one per character, so a commit message naming a sleep or a check
# is not one, and an offset in the mask is the same offset in the text. One pass that nests the way bash reads:
# inside "..", $( ) and backticks are code again, so a heredoc there has a body and a quote in that body does not
# end the outer string, though all of it stays masked. Inside one kind of quote the other kind is plain text ("the
# server's log"). A << in quotes, in a comment or in (( )) is no heredoc; a delimiter is its word with the quoting
# removed. st is the stack of open frames: S '..', A $'..', D "..", C $( ), P ( ), B backticks, R (( )), ( a
# parenthesis in (( )). Masked spans [ms, me) are byte offsets.
mask() { local LC_ALL=C; local s=$1 n=${#1} i=0 c st="" q=0 ms=() me=() mhd=() o="" p=0 k seg pad
  while ((i < n)); do c=${s:i:1}
    case ${st: -1} in
      S) [ "$c" = "'" ] && _mpop;;
      A) case $c in '\') i=$((i+1));; "'") _mpop;; esac;;
      D) case $c in '\') i=$((i+1));; '"') _mpop;; '`') st+=B;; '$') _mdollar;; esac;;
      R|'(') case $c in '(') st+='(';; ')') if [ "${st: -1}" = '(' ]; then st=${st%?}
               elif [ "${s:i+1:1}" = ')' ]; then i=$((i+1)); st=${st%?}; fi;; esac;;
      *) case $c in
        "'") _mpush S;;
        '"') _mpush D;;
        '\') i=$((i+1));;
        '$') if [ "${s:i+1:1}" = "'" ]; then i=$((i+1)); _mpush A; else _mdollar; fi;;
        '`') if [ "${st: -1}" = B ]; then st=${st%?}; else st+=B; fi;;
        '(') if [ "${s:i+1:1}" = '(' ]; then i=$((i+1)); st+=R; else st+=P; fi;;
        ')') [[ ${st: -1} == [CP] ]] && st=${st%?};;
        '#') if ((i == 0)) || [[ ${s:i-1:1} == [[:space:]\;\&\|\(] ]]; then
               seg=${s:i}; seg=${seg%%$'\n'*}; ((q)) || { ms+=("$i"); me+=($((i+${#seg}))); }; i=$((i+${#seg}-1)); fi;;
        '<') if [ "${s:i+1:1}" = '<' ]; then if [ "${s:i+2:1}" = '<' ]; then i=$((i+2)); else _mheredoc; fi; fi;;
        $'\n') ((${#mhd[@]})) && _mbodies;;
      esac;;
    esac
    i=$((i+1))
  done
  ((q)) && me+=("$n")
  for k in "${!ms[@]}"; do
    # One x per character: a UTF-8 continuation byte adds none.
    o+=${s:p:ms[k]-p}; seg=${s:ms[k]:me[k]-ms[k]}; seg=${seg//[$'\x80'-$'\xbf']/}
    printf -v pad '%*s' "${#seg}" ''; o+=${pad// /x}; p=${me[k]}
  done
  printf '%s\n' "$o${s:p}"; }
# mask's helpers, on its locals: open or close a quote frame (a masked span runs while any is open); read what
# follows a $ (( ( or $(( opens a frame); read a heredoc's operator and delimiter at $i into mhd; mask the bodies of
# the pending heredocs after the newline at $i.
_mpush() { ((q)) || ms+=("$i"); q=$((q+1)); st+=$1; }
_mpop() { st=${st%?}; q=$((q-1)); ((q)) || me+=($((i+1))); }
_mdollar() { if [ "${s:i+1:2}" = '((' ]; then i=$((i+2)); st+=R; elif [ "${s:i+1:1}" = '(' ]; then i=$((i+1)); st+=C; fi; }
_mheredoc() { local j=$((i+2)) t=0 w="" x
  [ "${s:j:1}" = - ] && { t=1; j=$((j+1)); }
  while [[ ${s:j:1} == [[:blank:]] ]]; do j=$((j+1)); done
  while ((j < n)); do x=${s:j:1}
    case $x in
      [[:space:]\;\&\|\<\>\(\)]) break;;
      \\) j=$((j+1)); w+=${s:j:1};;
      \') x=${s:j+1}; x=${x%%\'*}; w+=$x; j=$((j+${#x}+1));;
      \") x=${s:j+1}; x=${x%%\"*}; w+=$x; j=$((j+${#x}+1));;
      \$) if [ "${s:j+1:1}" = "'" ]; then j=$((j+1)); continue; fi; w+=$x;;
      *) w+=$x;;
    esac; j=$((j+1))
  done
  [ -n "$w" ] && mhd+=("$t$w"); i=$((j-1)); }
_mbodies() { local h b=$((i+1)) e l
  for h in "${mhd[@]}"; do e=$b
    while ((e < n)); do l=${s:e}; l=${l%%$'\n'*}
      [ "${h:0:1}" = 1 ] && l=${l#"${l%%[!$'\t']*}"}
      [ "$l" = "${h:1}" ] && break
      l=${s:e}; l=${l%%$'\n'*}; e=$((e+${#l}+1))
    done
    ((q || e == b)) || { ms+=("$b"); me+=($((e < n ? e : n))); }
    l=${s:e}; l=${l%%$'\n'*}; b=$((e+${#l}+1))
  done
  mhd=(); i=$((b-2)); }
# after_done <text>: what follows the last 'done', or the whole text when there is none.
after_done() { sed -E 's/.*(^|[;&|[:space:]])done([^[:alnum:]_]|$)//' <<<"$1"; }
# from_sleep <text> <mask>: the text from its first unquoted sleep to the end; or, when that sleep sits in a loop
# still open before it, from the loop keyword, since the loop's check runs again after the sleep. The nearest loop
# keyword wins, so a sleep in an outer loop after a closed inner one reads from the sleep. The caller has checked
# that the mask holds a sleep.
from_sleep() { local pre l; [[ $2 =~ $SLEEP ]]; pre=${2%%"${BASH_REMATCH[0]}"*}
  l=$(sed -nE "s/.*${LOOP_AT}((while|until|for)[[:space:]])/\\3/p" <<<"$pre")
  [ "$(after_done "$l")" = "$l" ] || l=""
  printf '%s\n' "${1:$(( ${#pre} - ${#l} ))}"; }
# readiness_exempt <file> <flat>: a loop whose until/while condition greps the file (a server's readiness line)
# waits on output, not on completion, since a server never completes. Not when, with such loops taken out, a sleep
# still comes before a read of the file, before the loop or after it. Reads the command as written, so a quoted path counts.
readiness_exempt() { local s=$2 rest="" m c re="${LOOP_AT}(until|while)[[:space:]]+([^;]*);[[:space:]]*do([^[:alnum:]_]|$)"
  while [[ $s =~ $re ]]; do
    m=${BASH_REMATCH[0]}; c=${BASH_REMATCH[4]}; rest+=${s%%"$m"*}; s=${s#*"$m"}
    if [[ $c =~ (^|[[:space:]])grep[[:space:]] && $c == *"$1"* ]]; then s=${s#*done}; else rest+=$m; fi
  done
  rest+=$s
  [ "$rest" != "$2" ] && ! grep -oE "$SLEEP.*" <<<"$rest" | grep -qF -- "$1"; }
# bg_writes <file> <transcript>: a run_in_background command of this session names the file. The grep only cuts a
# long transcript down to the lines naming the file before jq parses them; jq makes the decision.
bg_writes() { [ -f "$2" ] && grep -F -- "$1" "$2" | jq -e --arg f "$1" 'select(.type=="assistant") | .message.content[]? | select(.type=="tool_use" and .input.run_in_background==true and ((.input.command // "") | contains($f)))' >/dev/null 2>&1; }
# sleep_rule <command> <transcript>: block a foreground sleep whose answer is already on its way; the runtime
# wakes the session when the turn ends. Every other sleep passes. File checks read the command as written
# (a path may be quoted); peer and CI checks read it masked.
sleep_rule() { local flat masked raw after f loop wake="End the turn instead: its completion wakes this session, inside a subagent too"
  flat=$(tr '\n' ';' <<<"$1"); masked=$(mask "$1" | tr '\n' ';')
  grep -qE "$SLEEP" <<<"$masked" || return 0
  raw=$(from_sleep "$flat" "$masked"); after=$(from_sleep "$masked" "$masked")
  # A task output file is always a background task's; any other file counts when a background command names it.
  # A backtick ends a file name, and so do closing braces at its end; ${dir}/build.log stays whole.
  while IFS= read -r f; do
    readiness_exempt "$f" "$flat" && continue
    loop="For one that never exits (a server), wait on what it prints with an until-loop: until grep -q <ready> $f; do sleep 1; done"
    case $f in */tasks/*.output) block "sleep before reading a background task's output. $wake. $loop";; esac
    bg_writes "$f" "$2" && block "sleep before reading $f, which a background command of this session writes. $wake. $loop"
  done < <(grep -oE "[^[:space:];|&<>\"'=()\`]+" <<<"$raw" | sed -E 's/\}+$//' | grep -E '/tasks/[^/]+\.output$|\.(log|out|txt)$' | sort -u)
  grep -qE '(herdr\s+agent\s+(get|list|read)|orca-lc\s+(peers|inbox\s+read))\b' <<<"$after" && block "sleep before checking a peer. Its 'orca-lc notify' wakes this session once the turn ends; to block until it changes state, use 'herdr agent wait <peer> --until idle --timeout <ms>'"
  grep -qE 'gh\s+(pr\s+(view|checks)|run\s+(view|list))\b' <<<"$after" && block "sleep around a CI poll. Run 'gh pr checks <n> --watch' with run_in_background: true and end the turn; its completion wakes this session"
  return 0; }

US=$'\x1f' RS=$'\x1e' GS=$'\x1d' CM=$'\x1c' PFX='^([A-Za-z_][A-Za-z0-9_]*=.*|env|command|exec|time|nohup)$'
# tokenize <command>: the command's segments, into the caller's S_W (words, quotes removed, US-joined),
# S_P (1 when fed by an unquoted |, not ||), S_R (redirects "op GS target", RS-joined, removed from the
# words), S_H (1 when it carries a heredoc) and S_HEAD (index of its pipeline's head). Callers declare
# them local; it appends to them. ; & | ( ) and newlines end a segment. Redirects come from unquoted
# characters only, with an optional fd digit; >&N, N>&M and <&N are fd duplications with target &N.
# Heredoc bodies are skipped. An unquoted # starting a word right after a blank, newline, ; & or | (or at
# the start) comments out the rest of its line. $'..' and $".." drop the $, as bash does ($'..' follows \'
# and \\); dqs, dqn and dqh track $( ), ${ } and backticks inside ".." (_tdq); an unquoted $(( )) is one
# word (_tarith). It feeds the tool advice and, beside main_targets, the push and commit checks. A
# misread here can hide only what main_targets still reads, except where main's own quote reading drifts
# from bash; for those, S_AMB (the caller's) is set to 1 on a heredoc with no exact terminator or a quote
# the parse may have misread (_tdq, _tdqh, _tdqb): one left open, another escape in $'..', or, inside a $( ),
# ${ } or backtick of "..", a " or ', \, a # not after a word character, case, a ) or } that does not match
# the innermost open (, { or backtick, a heredoc WORD that is not plain text, or a heredoc body there with no
# terminator. A plain '..' there (_tdqsq) sets it only when a ; & | or newline is also in the open
# substitutions. new_targets then adds raw_targets.
# S_O, read only by git_targets, holds for each segment the operators between it and the one before, in order,
# one character each: ; & | ( ) and a for &&, o for ||; a newline is ; when none is pending or the last is ).
# It has one entry more than S_W: the operators after the last segment.
tokenize() {
  # LC_ALL=C first, alone: ${s:i:1} is O(1) per byte instead of O(i) per character, and n counts bytes
  local LC_ALL=C; local s=$1 n=${#1} i c tok="" has=0 q="" rop="" w=() r=() hd=0 np=0 hds=() dqs='' dqn=0 dqh=() dqx=0 dqp=0 tas=0 raw=${TK_RAW:-} ops="" amp=-1
  for ((i=0; i<n; i++)); do c=${s:i:1}
    if [ "$q" = "'" ]; then [ "$c" = "'" ] && q="" || tok+=$c
    elif [ "$q" = A ]; then   # $'..': \' and \\ followed, any other escape is not modelled
      if [ "$c" = "'" ]; then q=""
      elif [ "$c" = '\' ]; then
        [[ "${s:i+1:1}" == [\'\\] ]] || { S_AMB=1; tok+=$c; }
        tok+=${s:i+1:1}; i=$((i+1))
      else tok+=$c; fi
    elif [ "$q" = '"' ]; then case "$c" in '"'|'\'|'$'|'('|'{'|')'|'}'|'`'|"'"|'#'|'<'|$'\n'|c|';'|'&'|'|') _tdq;; *) tok+=$c;; esac
    else case "$c" in
      "'"|'"') if [ -n "$raw" ]; then tok+=$c; continue; fi; q=$c; has=1; dqs=''; dqn=0; dqh=(); dqx=0; dqp=0
        if [ "${tok: -1}" = '$' ] && _tansi; then tok=${tok%?}; [ "$c" = "'" ] && q=A; fi;;
      '\') tok+=${s:i+1:1}; i=$((i+1)); has=1;;
      ' '|$'\t') _tw;;
      '>'|'<') _tr;;
      '#') if [ "$has$tok" != 0 ] || [ -n "$raw" ] || { [ "$i" -gt 0 ] && [[ "${s:i-1:1}" != [' '$'\t'$'\n'';&|'] ]]; }; then tok+=$c
        else while [ $((i+1)) -lt "$n" ] && [ "${s:i+1:1}" != $'\n' ]; do i=$((i+1)); done; fi;;
      '&') if [ "${s:i+1:1}" = '>' ]; then _tr; else _tw; _ts; np=0
             # the second & of && is read here too, as before: amp keeps it from counting twice
             if [ "${s:i+1:1}" = '&' ]; then ops+=a; amp=$((i+1)); elif [ "$i" != "$amp" ]; then ops+='&'; fi; fi;;
      '|') _tw; _ts; if [ "${s:i+1:1}" = '|' ]; then i=$((i+1)); np=0; ops+=o; else np=1; ops+='|'; [ "${s:i+1:1}" = '&' ] && i=$((i+1)); fi;;
      ';'|'('|')') _tw; _ts; np=0; ops+=$c;;
      '$') tok+=$c; [ "${s:i+1:2}" = '((' ] && _tarith;;
      $'\n') _tw; _ts; np=0; [[ -z "$ops" || "$ops" == *')' ]] && ops+=';'; [ ${#hds[@]} -gt 0 ] && { if [ -z "$raw" ]; then _tb; else hds=(); fi; };;
      *) tok+=$c;;
    esac; fi
  done
  _tw; _ts; S_O+=("$ops")
  [ -n "$q" ] && S_AMB=1
  return 0
}
# tokenize's helpers, on its locals: end a word (a redirect target when an operator waits), end a segment,
# read a redirect operator at $i, skip heredoc bodies after the line at $i.
_tw() {
  if [ "$has$tok" != 0 ]; then
    if [ -n "$rop" ]; then r+=("$rop$GS$tok")
      case "$rop" in '<<'|'<<-') hds+=("$rop$GS$tok"); hd=1;; esac; rop=""
    else w+=("$tok"); fi
  fi; tok=""; has=0
}
# _tdq: one character $c inside "..". A $( ), ${ } or backtick opened in these quotes (dqs the stack of open
# (, { and backticks, dqn once any opened) is a shell of its own that this does not parse, except for
# heredocs (_tdqh, _tdqb: the body kept raw in the word, as bash reads it) and plain '..' (_tdqsq). What
# in one could end it, or the outer string, where bash would not, sets S_AMB (the list is at tokenize).
_tdq() {
  local z=${#dqs}
  if [ "$c" = '"' ]; then [ "$z" -gt 0 ] && S_AMB=1; q=""
  elif [ "$c" = '\' ]; then [ "$z" -gt 0 ] && S_AMB=1
    if [[ "${s:i+1:1}" == [\"\\\$\`] ]]; then tok+=${s:i+1:1}; i=$((i+1)); else tok+=$c; fi
  else tok+=$c
    case "$c" in
      '$') [[ "${s:i+1:1}" == [\(\{] ]] && { dqs+=${s:i+1:1}; dqn=1; tok+=${s:i+1:1}; i=$((i+1)); };;
      '('|'{') [ -n "$dqs" ] && dqs+=$c;;
      ')'|'}') if [ -n "$dqs" ]; then case "${dqs: -1}$c" in '()'|'{}') ;; *) S_AMB=1;; esac; _tdqpop
        elif [ "$dqn" = 1 ]; then S_AMB=1; fi;;
      '`') if [ "${dqs: -1}" = '`' ]; then _tdqpop; else dqs+=$c; fi; dqn=1;;
      ';'|'&'|'|') [ "$z" -gt 0 ] && _tdqsep;;
      "'") if _tdqsq; then [ "$dqp" = 0 ] || S_AMB=1; elif [ "$z" -gt 0 ]; then S_AMB=1; fi;;
      '#') [ "$z" -gt 0 ] && [[ "${s:i-1:1}" != [A-Za-z0-9_\$\{/.:=,+@%^~-] ]] && S_AMB=1;;
      c) [ "$z" -gt 0 ] && [ "${s:i:4}" = case ] && [[ "${s:i-1:1}" == [' '$'\t'$'\n'';&|(`'] ]] \
           && [[ "${s:i+4:1}" == [' '$'\t'$'\n'] ]] && S_AMB=1;;
      '<') [ "$z" -gt 0 ] && [ "${s:i+1:1}" = '<' ] && _tdqh;;
      $'\n') if [ ${#dqh[@]} -gt 0 ]; then _tdqb; elif [ "$z" -gt 0 ]; then _tdqsep; fi;;
    esac
  fi
  return 0
}
# _tdqsq: at a ' (not $') inside "..", with a ( innermost (of $( ), $(( )) or a subshell) and no backtick
# open, read to the next ' as bash does there, when that text holds none of " ` \ ( ) { } $ or a newline:
# skipping such text changes nothing this reader tracks, even in $(( )), where bash does not quote. False
# when it does not apply; the caller sets S_AMB either way.
_tdqsq() {
  [ "${dqs: -1}" = '(' ] && [[ "$dqs" != *'`'* ]] && [ "${s:i-1:1}" != '$' ] || return 1
  local t=${s:i+1}; t=${t%%"'"*}
  [ $((i+1+${#t})) -lt "$n" ] && [[ "$t" != *[\"\`\\\(\)\{\}\$$'\n']* ]] || return 1
  tok+=$t"'"; i=$((i+1+${#t})); dqx=1
}
# dqx: a '..' was read by _tdqsq in the open substitutions; dqp: a ; & | or newline is in them. Both at
# once, in either order, set S_AMB: the separator may start a command this reader does not parse, which
# the raw reading finds. A command first in the substitution, or in one nested in it, is not read, here or
# by main_targets. Both reset when the last open substitution closes (_tdqpop).
_tdqsep() { dqp=1; [ "$dqx" = 0 ] || S_AMB=1; }
_tdqpop() { dqs=${dqs%?}; [ -n "$dqs" ] || { dqx=0; dqp=0; }; }
# _tdqh: the << at $i inside a substitution of "..": queue its WORD (<<- marked by a leading 1). <<< is a
# here-string. A WORD that is not plain [A-Za-z0-9_] text, whole or in one pair of quotes, sets S_AMB.
_tdqh() {
  local j=$((i+2)) t=0 w e
  if [ "${s:j:1}" = '<' ]; then tok+='<<'; i=$((i+2)); return; fi
  [ "${s:j:1}" = - ] && { t=1; j=$((j+1)); }
  while [[ "${s:j:1}" == [' '$'\t'] ]]; do j=$((j+1)); done
  e=${s:j:1}
  if [[ "$e" == [\'\"] ]]; then w=${s:j+1}; w=${w%%"$e"*}; j=$((j+${#w}+2)); [ "${s:j-1:1}" = "$e" ] || w=""
  else w=${s:j}; w=${w%%[!A-Za-z0-9_]*}; j=$((j+${#w})); fi
  if [ -z "$w" ] || [[ "$w" == *[!A-Za-z0-9_]* ]] || { [ "$j" -lt "$n" ] && [[ "${s:j:1}" != [' '$'\t'$'\n'')|;&'] ]]; }; then
    S_AMB=1; return; fi
  tok+=${s:i+1:j-i-1}; i=$((j-1)); dqh+=("$t$w")
}
# _tdqb: at the newline at $i, keep each queued heredoc body raw in the word, through its terminator line;
# a body with no terminator runs to the end and sets S_AMB.
_tdqb() {
  local h l
  for h in "${dqh[@]}"; do
    while :; do
      [ $((i+1)) -lt "$n" ] || { S_AMB=1; dqh=(); return; }
      l=${s:i+1}; l=${l%%$'\n'*}; tok+=$'\n'$l; i=$((i+1+${#l}))
      [ "${h:0:1}" = 1 ] && while [ "${l:0:1}" = $'\t' ]; do l=${l:1}; done
      [ "$l" = "${h:1}" ] && break
    done
  done; dqh=()
}
# _tarith: at the $ of an unquoted $(( at $i, take the expansion to its matching )) into the word, so a <<
# in it is a shift, not a heredoc; one holding a quote, \, backtick or newline, or left open, is left to the
# main loop. A failed scan records where it stopped (tas) and no $(( before that is scanned again, so the
# scans stay linear in the command. A valid $(( )) nested in a failed one is then read character by
# character too: its << can read later lines as a heredoc body, hiding them from this reading, not from
# main_targets.
_tarith() {
  local j=$((i+3)) d=2
  [ "$j" -ge "$tas" ] || return 0
  while [ "$j" -lt "$n" ] && [ "$d" -gt 0 ]; do
    case "${s:j:1}" in '(') d=$((d+1));; ')') d=$((d-1));; [\'\"\`\\]|$'\n') tas=$j; return 0;; esac; j=$((j+1))
  done
  [ "$d" = 0 ] || { tas=$j; return 0; }; tok+=${s:i+1:j-i-1}; i=$((j-1))
}
# _tansi: true when the quote at $i follows a $ that bash reads as $'..' or $"..": an odd run of unescaped $
# (an even run is $$ pairs, the PID). An odd run of \ before the $ run escapes its first $.
_tansi() {
  local k=$((i-1)) d=0 b=0
  while [ "$k" -ge 0 ] && [ "${s:k:1}" = '$' ]; do d=$((d+1)); k=$((k-1)); done
  while [ "$k" -ge 0 ] && [ "${s:k:1}" = '\' ]; do b=$((b+1)); k=$((k-1)); done
  [ $(( (d - b % 2) % 2 )) = 1 ]
}
_ts() {
  rop=""
  if [ ${#w[@]} -gt 0 ]; then local k=${#S_W[@]} IFS=$US
    # ${r[*]-}: r is empty for a segment with no redirect, and unbound under set -u before bash 4.4
    S_W+=("${w[*]}"); IFS=$RS; S_R+=("${r[*]-}"); S_P+=("$np"); S_H+=("$hd"); S_O+=("$ops"); ops=""
    if [ "$np" = 1 ] && [ "$k" -gt 0 ]; then S_HEAD+=("${S_HEAD[k-1]}"); else S_HEAD+=("$k"); fi
  fi; w=(); r=(); hd=0
}
_tr() {
  local op fd=""
  # a lone fd digit before the operator belongs to it; fds other than 0 and 1 stay on the op (2> is no file write)
  if [ "$has" = 0 ] && [[ "$tok" =~ ^[0-9]$ ]]; then [[ "$tok" == [01] ]] || fd=$tok; tok=""; else _tw; fi
  case "${s:i:3}" in
    '<<<'|'<<-'|'&>>') op=${s:i:3}; i=$((i+2));;
    *) case "${s:i:2}" in
      '<<'|'>>'|'>|'|'&>') op=${s:i:2}; i=$((i+1));;
      # >&N, <&N, >&-, >&$fd (a space after the & allowed) duplicate an fd; >&word writes stdout and stderr to word, as &> does
      '>&'|'<&') _tdup && return; op='&>'; i=$((i+1));;
      *) op=$c;;
    esac;;
  esac
  rop=$fd$op
}
# _tdup: at >& or <&, read an fd word after optional blanks: digits, -, or a $name (bare or in ""). <& always duplicates;
# >& duplicates only when that word stands alone, otherwise it is >&word (return 1).
_tdup() {
  local j=$((i+2)) t="" dq=0
  while [[ "${s:j:1}" == [' '$'\t'] ]]; do j=$((j+1)); done
  [ "${s:j:2}" = '"$' ] && { dq=1; j=$((j+1)); }
  if [ "${s:j:1}" = '$' ]; then t='$'; j=$((j+1)); while [[ "${s:j:1}" == [A-Za-z0-9_{}] ]]; do t+=${s:j:1}; j=$((j+1)); done
    if [ "$dq" = 1 ]; then [ "${s:j:1}" = '"' ] || return 1; j=$((j+1)); fi
  else while [[ "${s:j:1}" == [0-9-] ]]; do t+=${s:j:1}; j=$((j+1)); done; fi
  if [ "${s:i:1}" = '>' ]; then
    case "$t" in ''|'$') return 1;; esac
    case "${s:j:1}" in ''|' '|$'\t'|$'\n'|';'|'|'|'&'|'<'|'>'|')') ;; *) return 1;; esac
  fi
  r+=(">&$GS&$t"); rop=""; i=$((j-1))
}
# _tb: skip each queued heredoc body through the line equal to its word (leading tabs dropped for <<-); a
# body with no such line runs to the end and sets S_AMB.
_tb() {
  local x op d rest ln
  for x in "${hds[@]}"; do op=${x%%"$GS"*}; d=${x#*"$GS"}
    while [ "$i" -lt "$n" ]; do rest=${s:i+1}; ln=${rest%%$'\n'*}; i=$((i+1+${#ln}))
      [ "$op" = '<<-' ] && ln=${ln#"${ln%%[!$'\t']*}"}
      [ "$ln" = "$d" ] && continue 2
    done
    S_AMB=1   # no exact terminator: the body ran to the end of the command
  done; hds=()
}
# _split <joined>: the caller's seg, split on US.
_split() { local x=$1; seg=(); while [[ "$x" == *"$US"* ]]; do seg+=("${x%%"$US"*}"); x=${x#*"$US"}; done; seg+=("$x"); }
_treset() { S_W=() S_P=() S_R=() S_H=() S_HEAD=() S_O=(); }
# raw_targets <verbs> <command> [dir]: git_targets over <command> read again with TK_RAW=1: ' and " plain
# characters, # never a comment, no heredoc body skipped.
raw_targets() { local S_W S_P S_R S_H S_HEAD S_O S_AMB=0 TK_RAW=1; _treset; tokenize "$2"; git_targets "$1" "${3:-$cwd}"; }
# new_targets <verbs> <command> [dir]: git_targets over the caller's tokenized <command>, plus raw_targets
# when that parse set S_AMB (not again inside a raw reading).
new_targets() {
  git_targets "$1" "${3:-$cwd}"; [ "$S_AMB" = 0 ] || [ -n "${TK_RAW:-}" ] || raw_targets "$1" "$2" "${3:-$cwd}"
}

# git_targets <verbs> [dir]: over the caller's segment list, "<verb> <dir>" for each `git [global opts] <verb>`
# with <verb> in the space-separated <verbs>, <dir> the directory it acts on. `cd <dir>` carries into later
# segments (relative to the one before, from the payload cwd) as far as bash carries it: not past the ) of
# its subshell, and past the } of its group. A cd that may not have taken effect leaves the dir before it and
# the one after it as candidates: one in a pipeline, in a list a single & ends (or inside such a list, at any
# depth, a ( included), right after ||, or after && once its && chain has ended. -C stacks on the dir; --git-dir names the repo, whose worktree is printed
# (--work-tree, else a linked worktree's, else the .git's parent). With candidates, a target prints
# "<verb>? <args>US<dir>" for each instead, <args> the RS-joined labels of every argument that left them: the
# argument itself, or for a cd that may not have taken effect CM, then B when only a list ending in a single &
# made it so (else U), then "cd <operand>" (see gate_push). `bash|sh -c "<cmd>"` is read as
# a command too, from the dir and candidates it is reached with, and as backgrounded throughout (GT_FB, the
# top frame's FB) when the bash -c itself is, after || or in a pipeline too.
# State, read and moved by git_seg: dir, the resolved dir; CA, the candidates (newline-joined, empty while dir
# is certain); UA, the labels of the arguments that left them (newline-joined, a newline in one made a space). The scopes are walked twice by _gt_walk, first by _gt_bg (BG,
# GBG, GNX, which need the end of a list), then by _gt_step. Frames (see _gt_walk) also hold FC, a group's
# place in its parent's list (_gt_ctx); FI an id; SD/SC/SU the state a subshell restores at its ); PD/PA the
# dirs and labels a cd after && left at that level, added to CA when the level's && chain ends; PT the
# TV_<NAME> values a statement after && set at that level, unknown once the chain ends (_tv_set).
git_targets() {
  local verbs=$1 dir=${2:-$cwd} seg=() n=${#S_W[@]} CA=${CA:-} UA=${UA:-} lv=0 fid=0 NB NC HC CTX \
    FT=(T) FG=("") FC=(C) FB=("${GT_FB:-0}") FI=(0) SD=() SC=() SU=() PD=("") PA=("") PT=("") LP=("") BG=() GBG=() GNX=() PBG=() \
    TV_HOME=${TV_HOME:+u} TV_PWD=${TV_PWD:+u} TV_CDPATH=${TV_CDPATH:+u} TV_GIT_DIR=${TV_GIT_DIR:+u} \
    TV_GIT_WORK_TREE=${TV_GIT_WORK_TREE:+u}
  _gt_walk _gt_bg
  _gt_walk _gt_step
}
# _braces <k>: NC the } and then NB the { that open segment k as words of their own (group delimiters, at
# most 8 { read), HC 1 when a command follows them.
_braces() { local x=${S_W[$1]}$US; NB=0 NC=0 HC=0
  while [ "${x:0:2}" = "}$US" ]; do NC=$((NC+1)); x=${x:2}; done
  while [ "${x:0:2}" = "{$US" ]; do NB=$((NB+1)); x=${x:2}; done
  [ -z "$x" ] || HC=1; }
# _gt_walk <handler>: the one walk over the segments' scopes, with one frame stack: lv the innermost frame, 0
# the top; FT[lv] T (the top), P (a subshell) or G (a group); FG[lv] a group's id g=k*8+i, for the i-th { that
# opens segment k (at most 8 read), or a subshell's, the count of ( read before it. For segment k (and the operators after the last one), it tells <handler>:
# "op <t>" for each list operator before it (; & o for ||, a for &&, |), "open [<i>]" once a ( or the i-th {
# is pushed, "close <i>|)" before the i-th } or a ) pops a frame, "seg" once its { and } are read (NB NC HC,
# see _braces), and "end" at the end. A ) with no open ( (a case pattern) is ignored; a ) also pops the
# groups inside its subshell.
_gt_walk() { local h=$1 k i t o pn=0
  lv=0 FT=(T) FG=("")
  for ((k=0; k<=n; k++)); do o=${S_O[k]:-}
    for ((i=0; i<${#o}; i++)); do t=${o:i:1}
      case $t in
        '(') lv=$((lv+1)); FT[lv]=P FG[lv]=$pn; pn=$((pn+1)); "$h" open;;
        ')') _gt_hasp || continue
          while :; do t=${FT[lv]}; "$h" close ")"; lv=$((lv-1)); [ "$t" = P ] && break; done;;
        *) "$h" op "$t";;
      esac
    done
    [ "$k" -lt "$n" ] || break
    _braces "$k"
    for ((i=0; i<NC; i++)); do [ "${FT[lv]}" = G ] || break; "$h" close "$i"; lv=$((lv-1)); done
    for ((i=0; i<NB && i<8; i++)); do lv=$((lv+1)); FT[lv]=G FG[lv]=$((k*8+i)); "$h" open "$i"; done
    "$h" seg
  done
  "$h" end
}
# _gt_bg: _gt_walk's first handler. BG[k]=1 when the list segment k is in ends with a single &; for a group g,
# GBG[g] the same, and GNX[g] the operator right after its }, when that } ends its segment; for a subshell p,
# PBG[p] the same. Each frame holds
# the segments and groups of its current list (LP) until a ; & ), its } or the end closes it.
_gt_bg() { local g t
  case $1 in
    op) case $2 in ';'|'&') _gt_end "$2";; esac;;
    open) LP[lv]=""; if [ "${FT[lv]}" = P ]; then LP[lv-1]+=" p${FG[lv]}"; else LP[lv-1]+=" g${FG[lv]}"; fi;;
    close) _gt_end "$2"; [ "$2" != ")" ] || return 0; g=${FG[lv]}
      if [ "$2" -eq $((NC-1)) ]; then t=${S_O[k+1]:-}; GNX[g]=${t:0:1}; else GNX[g]=""; fi;;
    seg) [ "$HC" = 0 ] || LP[lv]+=" $k";;
    end) while [ "$lv" -ge 0 ]; do _gt_end E; lv=$((lv-1)); done;;
  esac; }
_gt_end() { local e b=0; [ "$1" = '&' ] && b=1
  for e in ${LP[lv]}; do case $e in g*) GBG[${e#g}]=$b;; p*) PBG[${e#p}]=$b;; *) BG[e]=$b;; esac; done; LP[lv]=""; }
# _gt_step: _gt_walk's second handler, on git_targets' state: ; & and || end the current frame's && chain, as
# a } does; a ( saves the state its ) restores; a { takes its place in its parent's list (_gt_ctx, as git_seg
# reads a command's); each segment goes to git_seg.
_gt_step() { local g t
  case $1 in
    op) case $2 in ';'|'&'|o) _gt_chain;; esac;;
    open) g=${FG[lv]}
      if [ "${FT[lv]}" = P ]; then _gt_frame C "${PBG[g]:-0}"; SD[lv]=$dir SC[lv]=$CA SU[lv]=$UA; return; fi
      t=""; [ "$2" = 0 ] && t=${S_O[k]: -1}
      _gt_ctx "$t" "${GNX[g]:-}" "${GBG[g]:-0}"; _gt_frame "$CTX" "${GBG[g]:-0}";;
    close) if [ "$2" != ")" ]; then _gt_chain
      elif [ "${FT[lv]}" = P ]; then dir=${SD[lv]} CA=${SC[lv]} UA=${SU[lv]}; fi;;
    seg) _split "${S_W[k]}"; git_seg;;
  esac; }
# _gt_frame <ctx> <bg>: a new frame at lv, its place <ctx> (see _gt_ctx); FB[lv] 1 when <bg> is 1 or the frame
# around it has FB 1, so a frame inside a backgrounded list is so at any depth, past a ( too.
_gt_frame() { local b=$2; [ "${FB[lv-1]:-0}" = 0 ] || b=1
  fid=$((fid+1)); FC[lv]=$1 FB[lv]=$b FI[lv]=$fid PD[lv]="" PA[lv]="" PT[lv]=""; }
_gt_hasp() { local x; for ((x=lv; x>0; x--)); do [ "${FT[x]}" = P ] && return 0; done; return 1; }
# _gt_chain: the && chain of level lv has ended: the dirs its cds left join the candidates, and each value a
# statement in it set is unknown from here, unless a later statement set it again.
_gt_chain() { local x t
  while IFS= read -r x; do [ -n "$x" ] || continue; t=${x%%"$US"*}; [ "${!t}" != "${x#*"$US"}" ] || printf -v "$t" u
  done <<<"${PT[lv]}"; PT[lv]=""
  [ -n "${PD[lv]}" ] || return 0; _sadd CA "${PD[lv]}"$'\n'"$dir"; _sadd UA "${PA[lv]}"; PD[lv]="" PA[lv]=""; }
# _gt_ctx <before> <after> <bg>: CTX for a command whose list operator before it is <before> (empty when it is
# first in its list), after it <after>, in a list a single & ends when <bg> is 1: U (uncertain: a pipeline,
# after ||), B (uncertain: backgrounded only), A (after &&: certain while its && chain lasts) or C (certain).
_gt_ctx() { if [ "$1" = '|' ] || [ "$2" = '|' ] || [ "$1" = o ]; then CTX=U
  elif [ "$3" = 1 ]; then CTX=B; elif [ "$1" = a ]; then CTX=A; else CTX=C; fi; }
# _sin <var> <line>: status 0 when <line> is in the newline-joined set <var>.
_sin() { [[ $'\n'${!1}$'\n' == *$'\n'"$2"$'\n'* ]]; }
# _sadd <var> <lines>: each non-empty line not already in the newline-joined set <var>, added to it.
_sadd() { local x v=${!1}
  while IFS= read -r x; do [ -n "$x" ] && ! _sin v "$x" && v+=${v:+$'\n'}$x; done <<<"$2"
  printf -v "$1" %s "$v"; }
# _gt_cd <dir> <arg>: a cd to <dir>, as the command's place (ctx, alv) says: uncertain (U or B), it adds both
# dirs to the candidates; otherwise it is judged against <dir> only, and each && level in alv keeps the state
# before it.
_gt_cd() { local x s
  if [ "$ctx" = U ] || [ "$ctx" = B ]; then _sadd CA "$dir"$'\n'"$1"; _sadd UA "${2//$'\n'/ }"
  else
    # through the scalar s: bash 3.2's printf -v cannot set an array element
    for x in $alv; do s=${PD[x]}; _sadd s "$dir${CA:+$'\n'$CA}"; PD[x]=$s
      s=${PA[x]}; _sadd s "$UA"$'\n'"${2//$'\n'/ }"; PA[x]=$s; done; CA="" UA=""; fi
  dir=$1; }
# One segment of git_targets: reads and moves the caller's state, prints the target lines for git <verb>.
git_seg() {
  local j a d gd="" wt="" v o=${S_O[k]:-} nx=${S_O[k+1]:-} pre x ctx alv="" dc da
  j=$((NC+NB)); pre=""; [ "$NB" = 0 ] && pre=${o: -1}
  # each A level keeps the state before a cd; lv is one when the command follows && in its own list, with or
  # without a & ending that list
  _gt_ctx "$pre" "${nx:0:1}" 0; [ "$CTX" = A ] && alv=$lv
  _gt_ctx "$pre" "${nx:0:1}" "${BG[k]:-0}"
  # U when the command or a group it is in (up to its subshell) is, else B the same way
  ctx=$CTX
  for ((x=lv; x>0; x--)); do [ "${FT[x]}" = P ] && break
    case ${FC[x]} in U) ctx=U;; B) [ "$ctx" = U ] || ctx=B;; A) alv+=" $((x-1))"; [ "$ctx" = C ] && ctx=A;; esac; done
  # a frame inside a backgrounded list, past any ( (FB, see _gt_frame), makes a certain command B as well
  [ "$ctx" = U ] || [ "${FB[lv]:-0}" = 0 ] || ctx=B
  # NAME= words before the command: the tracked ones a prefix sets (pfx, as NAME=value lines)
  local pfx="" w ph=0 nw=0
  while [ $j -lt ${#seg[@]} ] && [[ "${seg[j]}" =~ $PFX ]]; do w=${seg[j]}
    case $w in HOME=*|CDPATH=*|GIT_DIR=*|GIT_WORK_TREE=*) pfx+=$w$'\n';; esac
    case $w in HOME=*) ph=1;; *=*) ;; *) nw=1;; esac
    j=$((j+1)); done
  # a statement made of assignments alone, or export's, sets them for the words after it
  if [ $j -ge ${#seg[@]} ] && [ "$nw" = 0 ]; then _tv_set "${seg[@]:NC+NB}"; return; fi
  case "${seg[j]:-}" in
    export) _tv_set "${seg[@]:j+1}"; return;;
    cd)
      # a flag, not RT_PH being set: bash 3.2's plain 'local' sets the name it declares
      local RT_PC RT_PH="" RT_HP=0; _pv CDPATH; RT_PC=$PV; [ "$ph" = 0 ] || { _pv HOME; RT_PH=$PV RT_HP=1; }
      read_target cd "$dir" "$CA" "${seg[@]:j+1}"
      x=U; [ "$ctx" = B ] && x=B
      if [ -n "$RT_DIR" ]; then _gt_cd "$RT_DIR" "$CM${x}cd $RT_OP"
      else _gt_unres CA UA "$dir" "$RT_UNRES"; _sadd CA "$RT_ADD"; fi
      TV_PWD=""; return;;
    bash|sh) [ "${seg[j+1]:-}" = -c ] || return
      # a tracked value the inner shell gets from a prefix is not read there
      local TV_HOME=$TV_HOME TV_CDPATH=$TV_CDPATH TV_GIT_DIR=$TV_GIT_DIR TV_GIT_WORK_TREE=$TV_GIT_WORK_TREE
      while IFS= read -r w; do [ -z "$w" ] || printf -v "TV_${w%%=*}" u; done <<<"$pfx"
      # a backgrounded bash -c runs its whole command in the background: its reading starts backgrounded (GT_FB),
      # whatever else makes it uncertain (ctx U after || or in a pipeline): its list ends with a single & (BG)
      # or it is inside a list that does, at any depth (FB)
      local GT_FB=0; [ "${BG[k]:-0}" = 0 ] && [ "${FB[lv]:-0}" = 0 ] || GT_FB=1
      local S_W S_P S_R S_H S_HEAD S_O S_AMB=0; _treset; tokenize "${seg[j+2]:-}"; new_targets "$verbs" "${seg[j+2]:-}" "$dir"
      return;;
    git) ;; *) return;;
  esac
  local gu=0 wu=0 go=0 wo=0
  d=$dir dc=$CA da=$UA; j=$((j+1))
  while [ $j -lt ${#seg[@]} ]; do a=${seg[j]}
    case "$a" in
      # a -C dir that is read ends the cd candidates, not those of an unreadable --git-dir or --work-tree
      -C) _gt_t C "${seg[j+1]:-.}" && { d=$RT_DIR; [ "$gu$wu" != 00 ] || dc="" da=""; }; j=$((j+2));;
      --git-dir) go=1; _gt_t gitdir "${seg[j+1]:-}" && gd=$RT_DIR gu=0 || gu=1; j=$((j+2));;
      --git-dir=*) go=1; _gt_t gitdir "${a#*=}" && gd=$RT_DIR gu=0 || gu=1; j=$((j+1));;
      --work-tree) wo=1; _gt_t worktree "${seg[j+1]:-}" && wt=$RT_DIR wu=0 || wu=1; j=$((j+2));;
      --work-tree=*) wo=1; _gt_t worktree "${a#*=}" && wt=$RT_DIR wu=0 || wu=1; j=$((j+1));;
      -c|--namespace|--config-env|--super-prefix) j=$((j+2));;
      -*) j=$((j+1));;
      *) break;;
    esac
  done
  v=${seg[j]:-}; [ -n "$v" ] && [[ " $verbs " == *" $v "* ]] || return 0
  # GIT_DIR / GIT_WORK_TREE, from a prefix or the command before, where no option names them
  [ "$go" = 1 ] || { _gt_env GIT_DIR gitdir; case $? in 0) gd=$RT_DIR;; 1) gu=1;; esac; }
  [ "$wo" = 1 ] || { _gt_env GIT_WORK_TREE worktree; case $? in 0) wt=$RT_DIR;; 1) wu=1;; esac; }
  gd=${gd%/}
  if [ "$wu" = 1 ]; then d=""
  elif [ -n "$wt" ]; then d=$wt
  elif [ "$gu" = 1 ]; then d=""
  elif [ -n "$gd" ]; then _gdwt "$gd"; d=$GW; fi
  if [ -z "$dc" ] && [ -n "$d" ]; then echo "$v $d"; return; fi
  _sadd dc "$d"; da=${da//$'\n'/$RS}
  while IFS= read -r x; do printf '%s? %s%s%s\n' "$v" "$da" "$US" "$x"; done <<<"$dc"
}
# _gt_t <kind> <arg>: read_target over one git option's value from git_seg's d and dc. Status 1 when it cannot
# be resolved: dc then takes d, the payload cwd and the dirs it names (a --git-dir's as their worktrees), da
# the argument's label.
_gt_t() { local x; read_target "$1" "$d" "$dc" "$2"; [ -z "$RT_DIR" ] || return 0
  _gt_unres dc da "$d" "$RT_UNRES"
  while IFS= read -r x; do [ -n "$x" ] || continue; [ "$1" = gitdir ] && { _gdwt "${x%/}"; x=$GW; }; _sadd dc "$x"; done <<<"$RT_ADD"
  return 1; }
# _gt_env <NAME> <kind>: a GIT_DIR/GIT_WORK_TREE the git command gets from a prefix (git_seg's pfx) or an
# earlier statement, through _gt_t. Status 2 when there is none, 1 when it cannot be read.
_gt_env() { local x
  _pv "$1"; x=$PV; if [ -z "$x" ]; then [[ $pfx == *"$1="* ]] && return 2
    _rt_val "$1"; case $? in 0) x=$RV;; 1) _gt_unres dc da "$d" "$1"; return 1;; *) return 2;; esac; fi
  _gt_t "$2" "$x"; }
# _gt_unres <cands var> <arg var> <dir> <arg>: a target that cannot be resolved from <dir>: <dir> and the payload
# cwd join the candidates, and <arg> joins the labels of the arguments that left them.
_gt_unres() { _sadd "$1" "$3"$'\n'"$cwd"; _sadd "$2" "${4//$'\n'/ }"; }
# _gdwt <git dir>: GW, the worktree a --git-dir names: a linked worktree's, else the .git's parent.
_gdwt() { if [ -f "$1/gitdir" ]; then GW=$(dirname "$(cat "$1/gitdir")"); else GW=${1%/.git}; fi; }
# _pv <NAME>: PV, the value of the last NAME= line in git_seg's pfx; empty when none.
_pv() { local l; PV=""; [[ $pfx == *"$1="* ]] || return 0
  while IFS= read -r l; do case $l in "$1="*) PV=${l#*=};; esac; done <<<"$pfx"; }
# _tv_set <word>...: the tracked NAME=value words of a statement, into TV_<NAME> (see _rt_val): unknown when
# the value holds a $ or backtick or the statement may not run (git_seg's ctx is U). After && (ctx A) the
# value is known for the rest of the chain: each && level in alv (see git_seg) notes it in PT, and _gt_chain
# makes it unknown when that level's chain ends. A backgrounded statement (ctx B) runs in the one background
# shell its list runs in, so it is read as it would be without the &, up to that list's end: a frame inside
# such a list ends with it (_rt_val), and a list of lv's own that the & ends notes it in PT[lv] too.
_tv_set() { local w n v x s tl=$alv
  [ "$ctx" != B ] || [ "${BG[k]:-0}" = 0 ] || [[ " $tl " == *" $lv "* ]] || tl+=" $lv"
  for w in "$@"; do case $w in HOME=*|PWD=*|CDPATH=*|GIT_DIR=*|GIT_WORK_TREE=*) ;; *) continue;; esac
    n=TV_${w%%=*} v=${w#*=}
    if [[ $v == *[\$\`]* ]] || [ "$ctx" = U ] || { [ -n "${tl// /}" ] && [[ $v == *$'\n'* ]]; }; then
      printf -v "$n" u; continue; fi
    printf -v "$n" %s "v${FI[lv]}:$v"
    for x in $tl; do s=${PT[x]}; s+=${s:+$'\n'}$n$US${!n}; PT[x]=$s; done
  done; }

# main_targets <verb> <command> [dir]: origin/main's reading (its git_targets/git_seg), kept verbatim but
# for the names, and run in the caller's locale as on main (its [A-Za-z] ranges follow it). Push and commit
# detection take the union of its targets and git_targets', so the new reading can only add to what main
# gates. It reads heredoc bodies and # as commands, as main did. It prints the directory each
# `git [global opts] <verb>` in the command acts on, one per line. Words split with shell quoting; ; & | ( ) and newlines end a segment. `cd <dir>` carries
# into later segments (relative to the one before, from the payload cwd); -C stacks on it; --git-dir names
# the repo, whose worktree is printed (--work-tree, else a linked worktree's, else the .git's parent).
# `bash|sh -c "<cmd>"` is read as a command too.
main_targets() {
  local verb=$1 s=$2 dir=${3:-$cwd} w=() tok="" has=0 q="" c i n=${#2} sep=$'\x1f'
  for ((i=0; i<n; i++)); do c=${s:i:1}
    if [ "$q" = "'" ]; then [ "$c" = "'" ] && q="" || tok+=$c
    elif [ "$q" = '"' ]; then
      if [ "$c" = '"' ]; then q=""; elif [ "$c" = '\' ] && [[ "${s:i+1:1}" == [\"\\\$\`] ]]; then tok+=${s:i+1:1}; i=$((i+1)); else tok+=$c; fi
    else case "$c" in
      "'"|'"') q=$c; has=1;;
      '\') tok+=${s:i+1:1}; i=$((i+1)); has=1;;
      ' '|$'\t') [ "$has$tok" != 0 ] && w+=("$tok"); tok=""; has=0;;
      ';'|'&'|'|'|'('|')'|$'\n') [ "$has$tok" != 0 ] && w+=("$tok"); w+=("$sep"); tok=""; has=0;;
      *) tok+=$c;;
    esac; fi
  done
  [ "$has$tok" != 0 ] && w+=("$tok"); w+=("$sep")
  local seg=() x
  for x in "${w[@]}"; do if [ "$x" = "$sep" ]; then [ ${#seg[@]} -gt 0 ] && main_seg; seg=(); else seg+=("$x"); fi; done
}
# main_union <verbs> <command>: "<verb> <dir>" from main_targets for each verb. main_targets builds words
# from contiguous characters, dropping only ' " and \ (at every bash -c level too), so it is skipped for a
# verb the command does not hold once those are removed.
main_union() {
  local v; for v in $1; do [[ ${2//[\'\"\\]/} != *"$v"* ]] || main_targets "$v" "$2" | sed "s/^/$v /"; done
}
# gate_push <targets>: block on the first "push <dir>" line whose Orca repo has no fresh gate marker. Then the
# "push? <arg>US<dir>" lines, a target the new reading could not resolve and one dir it may be: every such dir
# whose Orca repo is stale is listed in one block (10 at most), with the arguments that were not read and the
# cds that may not have taken effect (git_targets' CM labels), each with its ways on.
gate_push() {
  local t a="" l="" n=0 r k="" m="" u="" b="" ways="Run 'orca-lc gate' there"
  while IFS= read -r t; do
    [ -n "$(orca_root "$t")" ] || continue
    (cd "$t" && orca-lc gate-fresh) || block "git push blocked: gate marker missing or stale for $t. Run 'orca-lc gate' there and push only after it passes"
  done < <(sed -n 's/^push //p' <<<"$1")
  while IFS= read -r t; do
    r=${t##*"$US"} t=${t%"$US"*}
    # each dir once; only a stale Orca repo counts
    _sin k "$r" && continue
    _sadd k "$r"
    [ -n "$(orca_root "$r")" ] || continue
    if (cd "$r" && orca-lc gate-fresh) >/dev/null 2>&1; then continue; fi
    _sadd a "${t//$RS/$'\n'}"
    n=$((n+1)); [ "$n" -gt 10 ] || l+=$'\n'$r
  done < <(sed -n 's/^push? //p' <<<"$1")
  [ "$n" = 0 ] && return
  [ "$n" -le 10 ] || l+=$'\n'"+ $((n-10)) dirs"
  while IFS= read -r t; do case $t in
    "$CM"B*) _sadd b "${t:2}";; "$CM"*) _sadd u "${t:2}";; *) _sadd m "$t";; esac; done <<<"$a"
  a=""; [ -z "$m" ] || a+="; cannot resolve '${m//$'\n'/"', '"}'"
  [ -z "$u" ] || a+="; '${u//$'\n'/"', '"}' may not have taken effect"
  [ -z "$b" ] || a+="; '${b//$'\n'/"', '"}' may not have taken effect: its list ends with a single '&', so it runs in the background"
  [ -n "$a" ] || a="; cannot resolve the target"
  { [ -n "$b" ] && [ -z "$m$u" ]; } || ways+=", or name the directory literally"
  [ -z "$b" ] || ways+=", or run the push without the '&'"
  block "git push blocked: ${a#; }; judged against these dirs, whose gate marker is missing or stale:$l"$'\n'"$ways"
}
# One segment of main_targets: reads and moves the caller's $dir, prints a target when it is git <verb>.
main_seg() {
  local j=0 a d gd="" wt=""
  while [ $j -lt ${#seg[@]} ] && [[ "${seg[j]}" =~ ^([A-Za-z_][A-Za-z0-9_]*=.*|env|command|exec|time|nohup)$ ]]; do j=$((j+1)); done
  case "${seg[j]:-}" in
    cd) a=${seg[j+1]:-"~"}; [ "$a" = - ] || dir=$(absdir "$dir" "$a"); return;;
    bash|sh) [ "${seg[j+1]:-}" = -c ] && main_targets "$verb" "${seg[j+2]:-}" "$dir"; return;;
    git) ;; *) return;;
  esac
  d=$dir; j=$((j+1))
  while [ $j -lt ${#seg[@]} ]; do a=${seg[j]}
    case "$a" in
      -C) d=$(absdir "$d" "${seg[j+1]:-.}"); j=$((j+2));;
      --git-dir) gd=$(absdir "$d" "${seg[j+1]:-}"); j=$((j+2));;
      --git-dir=*) gd=$(absdir "$d" "${a#*=}"); j=$((j+1));;
      --work-tree) wt=$(absdir "$d" "${seg[j+1]:-}"); j=$((j+2));;
      --work-tree=*) wt=$(absdir "$d" "${a#*=}"); j=$((j+1));;
      -c|--namespace|--config-env|--super-prefix) j=$((j+2));;
      -*) j=$((j+1));;
      *) break;;
    esac
  done
  [ "${seg[j]:-}" = "$verb" ] || return 0
  gd=${gd%/}
  if [ -n "$wt" ]; then echo "$wt"
  elif [ -n "$gd" ] && [ -f "$gd/gitdir" ]; then dirname "$(cat "$gd/gitdir")"
  elif [ -n "$gd" ]; then echo "${gd%/.git}"
  else echo "$d"; fi
}

# Value-taking options per command, so a value is never read as a file operand.
VO_head=" -n -c --lines --bytes "
VO_grep=" -A -B -C -m -e -f -d -D --after-context --before-context --context --max-count --regexp --file --directories --devices --include --exclude --exclude-dir --label "
VO_rg=" -A -B -C -m -e -f -g -t -T -j -M --glob --type --type-not --max-count --regexp --file --threads --max-columns "
VO_ag=" -A -B -C -m -G --file-search-regex --ignore --max-count "
VO_sed=" -e -f -l --expression --file --line-length "
# _cw <k>: segment k's command word, prefixes skipped.
_cw() { local seg=() j=0; _split "${S_W[$1]}"; while [ $j -lt ${#seg[@]} ] && [[ "${seg[j]}" =~ $PFX ]]; do j=$((j+1)); done; echo "${seg[j]:-}"; }
# _dev <path>: a device no write to counts as a file write (design.md Decisions).
_dev() { case "$1" in /dev/null|/dev/stdout|/dev/stderr|/dev/tty) return 0;; esac; return 1; }
# tool_scan: "<kind> <cmd>" for the first segment of the caller's list that reads (read), searches
# (search), lists (glob), writes a new file (write) or changes one (edit) with a command a dedicated tool covers.
tool_scan() { local k o; for ((k=0; k<${#S_W[@]}; k++)); do o=$(tool_seg "$k"); [ -n "$o" ] && { echo "$o"; return; }; done; }
tool_seg() {
  local k=$1 seg=() j=0 c vo="" fl=" " ops=() a x ch m e=0 p op t h in=0 rd=()
  _split "${S_W[k]}"
  while [ $j -lt ${#seg[@]} ] && [[ "${seg[j]}" =~ $PFX ]]; do j=$((j+1)); done
  c=${seg[j]:-}
  case "$c" in
    bash|sh) if [ "${seg[j+1]:-}" = -c ]; then local S_W S_P S_R S_H S_HEAD S_O; _treset; tokenize "${seg[j+2]:-}"; tool_scan; fi; return;;
    find) for x in "${seg[@]}"; do case "$x" in -exec|-execdir|-ok|-okdir|-delete) return;; esac; done; echo "glob find"; return;;
    head|tail) vo=$VO_head;; grep|egrep|fgrep) vo=$VO_grep;; rg) vo=$VO_rg;; ag) vo=$VO_ag;; sed) vo=$VO_sed;;
    cat|less|more|bat|tee|echo|printf) ;;
    *) return;;
  esac
  for ((j=j+1; j<${#seg[@]}; j++)); do a=${seg[j]}
    if [ "$a" = - ] && [ $e = 0 ]; then in=1   # - is stdin, not a file operand
    elif [ $e = 1 ] || [[ "$a" != -* ]]; then ops+=("$a")
    elif [ "$a" = -- ]; then e=1
    elif [[ "$a" == --* ]]; then fl+="${a%%=*} "; [[ "$a" != *=* && "$vo" == *" $a "* ]] && j=$((j+1))
    else for ((m=1; m<${#a}; m++)); do ch=-${a:m:1}; fl+="$ch "
        if [[ "$vo" == *" $ch "* ]]; then [ $m -eq $((${#a}-1)) ] && j=$((j+1)); break; fi
      done
    fi
  done
  # Stdin: piped in, a - operand, or a <, <<, <<- or <<< redirect on the segment.
  x=${S_R[k]}; while [ -n "$x" ]; do rd+=("${x%%"$RS"*}"); [[ "$x" == *"$RS"* ]] && x=${x#*"$RS"} || x=""; done
  # ${rd[@]+…}: an empty array is unbound under set -u before bash 4.4
  [ "${S_P[k]}" = 1 ] && in=1
  for x in ${rd[@]+"${rd[@]}"}; do case "${x%%"$GS"*}" in '<'|'<<'|'<<-'|'<<<') in=1;; esac; done
  case "$c" in cat|echo|printf)
    for x in ${rd[@]+"${rd[@]}"}; do op=${x%%"$GS"*}; t=${x#*"$GS"}
      { _dev "$t" || [[ "$t" == '&'* ]]; } && continue
      case "$op" in '>'|'>|'|'&>') echo "write $c"; return;; '>>'|'&>>') echo "edit $c"; return;; esac
    done;;
  esac
  case "$c" in
    cat|head|tail|less|more|bat) [ ${#ops[@]} -gt 0 ] || return
      # following a growing file is something Read cannot do
      [ "$c" = tail ] && [[ "$fl" =~ \ (-f|-F|--follow)\  ]] && return
      [ "$c" = less ] && [[ " ${ops[*]} " == *" +F "* ]] && return
      echo "read $c";;
    sed) p=1; [[ "$fl" =~ \ (-e|-f|--expression|--file)\  ]] && p=0
      if [[ "$fl" =~ \ (-i|--in-place)\  ]]; then [ ${#ops[@]} -gt $p ] && echo "edit sed"
      elif [[ "$fl" =~ \ (-n|--quiet|--silent)\  ]]; then [ ${#ops[@]} -gt $p ] && echo "read sed"; fi;;
    grep|egrep|fgrep|rg|ag) [ "$c" = rg ] && [[ "$fl" == *" --files "* ]] && { echo "glob rg"; return; }
      p=1; [[ "$fl" =~ \ (-e|-f|--regexp|--file)\  ]] && p=0
      if [ ${#ops[@]} -gt $p ]; then echo "search $c"
      elif [ "$in" != 1 ]; then
        case "$c" in rg|ag) echo "search $c";; *) [[ "$fl" =~ \ (-r|-R|--recursive|--dereference-recursive)\  ]] && echo "search $c";; esac
      fi;;
    tee) [ ${#ops[@]} -gt 0 ] || return; m=""; for x in "${ops[@]}"; do _dev "$x" || m=f; done; [ "$m" = f ] || return; h=${S_HEAD[k]}
      if [ "${S_H[h]}" = 1 ] || [[ "$(_cw "$h")" =~ ^(cat|echo|printf)$ ]]; then
        if [[ "$fl" =~ \ (-a|--append)\  ]]; then echo "edit tee"; else echo "write tee"; fi
      fi;;
  esac
}

# push, commit and file edits are judged in the repo they act on, not the session's cwd: a push into an
# Orca repo is gated from wherever it is typed, and one into a repo without .orca/config.json is left alone
# even from an Orca cwd. An Edit/Write is judged by the repo and worktree holding the file: its testGlob,
# matched against the file's path inside that worktree, and its test lock. Everything else stays active
# only where the cwd's repo carries the config.
root=""; [ -n "$nocwd" ] || root=$(orca_root .)
case "$tool" in
  Bash)
    cmd=$(jq -r '.tool_input.command // ""' <<<"$in")
    # push and commit take the union with origin/main's reading, so nothing is gated less than on main.
    # main's push reading and the merge check run and block first, as on main, so what main blocks is blocked
    # as soon as on main; then one parse for every other consumer, whose push targets are all checked (those
    # main found again: a cheap check, and no filter to misread a path)
    gate_push "$(main_union push "$cmd")"
    [ -n "$root" ] && grep -qE '(^|[;&|]\s*)git\s+merge([^-[:alnum:]_]|$)' <<<"$cmd" && block "git merge blocked: PRs merge on GitHub (gh pr merge). A local merge closes the PR without review"
    _treset; S_AMB=0; tokenize "$cmd"
    tg=$({ new_targets "push commit" "$cmd"; main_union commit "$cmd"; } | awk '!x[$0]++')
    gate_push "$tg"
    # the first commit target in an Orca repo, from either reading: one the new reading alone finds
    # elsewhere never hides the one main reports
    t=""; while IFS= read -r ct; do [ -n "$(orca_root "$ct")" ] && { t=$ct; break; }; done < <(sed -n -e 's/^commit //p' -e "s/^commit? .*$US//p" <<<"$tg")
    if [ -n "$t" ]; then
      # Ticket from the committed tree (its path and branch), not the identity: that falls back to the project name.
      crole=$(orca-lc name 2>/dev/null | jq -r '.role // ""'); tk=$(cd "$t" && orca-lc ticket 2>/dev/null)
      case "$crole" in ""|session|orchestrator) ;; *) [ -n "$tk" ] && advise "Once this commit lands, report it: orca-lc notify $tk --role orchestrator \"<sha> <subject>\"";; esac
    fi
    [ -n "$root" ] || exit 0
    [ "$(jq -r '.tool_input.run_in_background // false' <<<"$in")" = true ] || sleep_rule "$cmd" "$(jq -r '.transcript_path // empty' <<<"$in")"
    grep -qE '(^|[;&|]\s*)git\s+rebase\b' <<<"$cmd" && advise "After the rebase, run the gate's type check even when git reports no conflict: two edits to different lines of one logic rebase clean and still break the build."
    # discovery-shaped commands over source: the graph answers cheaper. Off until sourceGlob is set.
    src=$(jq -r '.sourceGlob // empty' "$root/.orca/config.json")
    if [ -n "$src" ] && grep -qE '^\s*(rg|grep|egrep|ag)\b' <<<"$cmd" && grep -qE "$src" <<<"$cmd"; then
      pat=$(grep -oE "(rg|grep|egrep|ag)\b[^'\"]*['\"]([^'\"]+)['\"]" <<<"$cmd" | sed -E "s/.*['\"]([^'\"]+)['\"]$/\1/" | head -1)
      if [ -n "$pat" ] && grep -qE '^[A-Za-z_][A-Za-z0-9_]*$' <<<"$pat"; then
        advise "Graph answers this in one call: codegraph_explore \"$pat\" returns its source, callers and blast radius. Use Bash grep only if the graph has no such symbol."
      else
        advise "Searching source by phrase: codebase-memory search_graph (semantic mode) finds it by meaning; codegraph_explore by symbol. Use Bash grep only if neither knows it."
      fi
    fi
    if [ -n "$src" ] && grep -qE '^\s*(cat|sed\s+-n|head|tail)\b' <<<"$cmd" && grep -qE "$src" <<<"$cmd"; then
      advise "Reading a source file: codegraph_explore <file or symbol> gives line-numbered source plus who calls it; Read gives the file. Bash cat sends the whole file as command output."
    fi
    # Bash reading, searching or writing files the dedicated tools cover: once per session per kind.
    [ "$(jq '.toolAdvice == false' "$root/.orca/config.json")" = true ] && exit 0   # only a JSON false, not "false"
    ta=$(tool_scan); [ -n "$ta" ] || exit 0
    ta_kind=${ta%% *} ta_cmd=${ta#* }; ta_mk=$ta_kind; case "$ta_kind" in edit) ta_mk='write';; glob) ta_mk='search';; esac
    sid=$(jq -r '.session_id // ""' <<<"$in")
    if [[ "$sid" =~ ^[A-Za-z0-9_-]+$ ]]; then
      ta_dir="$(git rev-parse --git-dir)/orca-tool-advice"
      [ -e "$ta_dir/$sid-$ta_mk" ] && exit 0
      mkdir -p "$ta_dir" && : > "$ta_dir/$sid-$ta_mk"
    fi
    ta_off="Set toolAdvice: false in .orca/config.json to silence this."
    case "$ta_kind" in
      read) advise "Bash \`$ta_cmd\` reads a file: the Read tool covers it (line-numbered, no output cap). $ta_off";;
      search) advise "Bash \`$ta_cmd\` searches files: the Grep tool covers it. $ta_off";;
      glob) advise "Bash \`$ta_cmd\` lists files: the Glob tool covers it. $ta_off";;
      write) advise "Bash \`$ta_cmd\` writes a file: the Write tool covers it. $ta_off";;
      edit) advise "Bash \`$ta_cmd\` changes a file: the Edit tool covers it. $ta_off";;
    esac
    ;;
  Edit|Write|MultiEdit)
    f=$(jq -r '.tool_input.file_path // ""' <<<"$in")
    # ~ and ~/ expand to $HOME, as Claude Code does, for the test lock and the leak scan alike. With HOME unset or
    # empty ~ stays as written: set -u would abort the hook, and exit 1 lets the edit through unchecked.
    # shellcheck disable=SC2088 # "~" is matched literally on purpose; $HOME is what it is replaced with
    if [ -n "${HOME:-}" ]; then case "$f" in "~") f=$HOME;; "~/"*) f=$HOME/${f#"~/"};; esac; fi
    # The test-edit lock ends with return, never exit: the leak scan below must run for every edit.
    test_lock() { local win p t n anc m froot glob rp rel c hit="" cands=()
      [ -n "$f" ] || return 0
      # Absolute when it starts with /, or on Windows (Git Bash, MSYS, Cygwin) with a drive (C:\ or C:/) or \\
      # (UNC); anything else is relative to the payload cwd.
      # On Windows \ reads as /; elsewhere it is an ordinary filename character and stays in its segment.
      # Then . and .. collapse as text, as Claude Code does before it follows any link.
      win=""; case "$(uname -s 2>/dev/null)" in MINGW*|MSYS*|CYGWIN*) win=1;; esac
      case "$f" in
        /*) p=$f;;
        [A-Za-z]:[\\/]*|'\\'*) if [ -n "$win" ]; then p=$f; else p=$cwd/$f; fi;;
        *) p=$cwd/$f;;
      esac
      [ -n "$win" ] && p=${p//\\//}
      p=$(textpath "$p")
      # m is the physical path; testGlob matches it relative to the Orca root that holds it (below). A
      # symlinked file is judged as its target: readlink -f gives it already physical, for that repo, that
      # lock, that path. Otherwise each existing dir goes through cd -P, so a symlinked dir shows as its
      # target, and the missing tail stays as written; p if a dir can't be entered.
      if [ -L "$p" ] && t=$(readlink -f "$p" 2>/dev/null) && [ -n "$t" ]; then m=$t
      elif abspath "$p" "$win"; then m=$ap; else m=$p; fi
      # Nearest existing ancestor of the file's directory, for its repo and lock: a new file in a new dir
      # resolves through the first one that exists. Ends at a fixpoint (/, a missing drive root): no repo.
      anc=${m%/*}
      while :; do
        case "$anc" in ""|[A-Za-z]:) anc=$anc/;; esac
        [ -d "$anc" ] && break
        n=${anc%/*}; case "$n" in ""|[A-Za-z]:) n=$n/;; esac
        [ "$n" != "$anc" ] || return 0
        anc=$n
      done
      froot=$(orca_root "$anc")
      [ -n "$froot" ] || return 0
      glob=$(jq -r '.testGlob // empty' "$froot/.orca/config.json")
      [ -n "$glob" ] || return 0
      # testGlob sees the path relative to the file's Orca root, so no directory above the repo counts. Both
      # roots are physical: git prints C:/ on Git Bash where m reads /c/, so froot goes through abspath too.
      # rel and /rel are both tried: [/\\]tests[/\\] needs the leading separator, ^tests/ must not have it.
      # A file not under that root is matched whole, as before: the lock fails closed.
      if abspath "$froot" "$win"; then rp=$ap; else rp=$froot; fi
      case "$m" in
        "${rp%/}/"*) rel=${m#"${rp%/}/"}; cands=("$rel" "/$rel");;
        *) cands=("$m");;
      esac
      for c in "${cands[@]}"; do grep -qE "$glob" <<<"$c" && { hit=1; break; }; done
      if [ -n "$hit" ] && [ ! -f "$(git -C "$anc" rev-parse --absolute-git-dir)/orca-allow-test-edits" ]; then
        block "test file edit blocked. Fixing code must not weaken its checks. If the test itself is wrong or a scenario is missing, run 'orca-lc test-lock on' in the worktree that holds the file and say why in the commit body"
      fi
    }
    test_lock
    # Handoffs and discoveries are read by every session: scan what is about to land there. Labels never carry the
    # file name, so no output line can echo a denylisted one. Exit 1 blocks with the hits; any exit but 0 and 1 (an
    # unreadable denylist, an orca-lc without leak-check) blocks too, since the write was not checked.
    if [ -n "$root" ] && [ "$(jq -r '.leakCheck // empty' "$root/.orca/config.json")" = true ]; then
      sh=$(orca-lc config sharedDir 2>/dev/null); sh=${sh:-$root/.orca}
      dd=$(orca-lc config discoveriesDir 2>/dev/null); dd=${dd:-discoveries}
      case "$f" in */*) dir=${f%/*}; dir=${dir:-/};; *) dir=.;; esac # not dirname: $(...) strips a trailing newline
      abspath "$dir" && dir=$ap || dir=""; kind=""
      for k in "handoff:$sh/handoffs" "discovery:$sh/$dd"; do
        abspath "${k#*:}" || continue; base=$ap
        [ -n "$dir" ] && [ -n "$base" ] && [[ "$dir/" == "$base/"* ]] && { kind=${k%%:*}; break; }
      done
      if [ -n "$kind" ]; then
        hits=""
        scan() { local o s why=""; o=$(orca-lc leak-check --stdin "$1" 2>&1); s=$?
          case $s in
            0) ;;
            1) hits+=$(grep -v '^leak-check:' <<<"$o")$'\n';;
            # Only the fixed unreadable-list line is echoed; any other output may carry a path.
            *) why=$(grep -m1 -oE '^orca-lc: leak-check: (global|project) denylist unreadable$' <<<"$o") && why=" (${why#orca-lc: })"
               block "$kind write blocked: leak scan failed (exit $s), write not checked$why";;
          esac; }
        scan "$kind file name" <<<"$(basename "$f")"
        if [ "$tool" = MultiEdit ]; then
          n=$(jq '.tool_input.edits | length' <<<"$in")
          for ((i = 0; i < n; i++)); do scan "$kind body" < <(jq -r --argjson i "$i" '.tool_input.edits[$i].new_string // ""' <<<"$in"); done
        else
          scan "$kind body" < <(jq -r '.tool_input.content // .tool_input.new_string // ""' <<<"$in")
        fi
        [ -n "$hits" ] && block "$kind write blocked: denylisted term. Location, then the denylist line that matched:
${hits%$'\n'}
"
      fi
    fi
    ;;
esac
exit 0
