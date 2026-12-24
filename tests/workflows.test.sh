# Checks that .github/workflows pins its actions (#170): a `uses:` ref names a 40-hex commit SHA and a
# `# vX.Y.Z` release comment, since a tag can be moved to other code and a commit cannot. Local actions
# (./…) and docker:// are exempt. A line scan, not a YAML parser: it catches unpinned refs as workflows
# are written, not YAML written to evade it, which review on the PR covers (design.md "Known limits").
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
shopt -s nullglob

# A pinned value: owner/repo[/path]@<40-hex sha> followed by a # vMAJOR.MINOR.PATCH comment naming the
# exact release. The owner part takes no @, space or quote, so an unclosed quote is rejected.
pin="^[^@ \"']+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|\$)"

# The scan reads a line's structure from its normalized copy (see normalize), where a quoted uses key
# is already bare: the key is uses, optional whitespace, then a colon. Node properties (a !tag, an
# &anchor or a verbatim !<…> tag, read up to its >, then whitespace) may stand before it. A verbatim
# tag (vtag) may hold a comma, which no other tag may; normalize makes it !<> where a node can start.
key="uses[[:space:]]*:"
vtag="!<[^>]*>"
props="([!&][^][:space:],{}[]*|$vtag)[[:space:]]+"
# A block key, at line start or after `- `; group 1 ends at the key's column. raw_key is the same key
# on the raw line, bare or quoted, which the value is read after.
block_key="^([[:space:]]*(-[[:space:]]+)?)($props)*$key"
raw_key="^[[:space:]]*(-[[:space:]]+)?($props)*(uses|\"uses\"|'uses')[[:space:]]*:"
# A document-start marker: --- at the line's start (anchored where it is used), then whitespace.
doc_start="---[[:space:]]+"
# A line opens a flow collection when its value, after a document-start marker or after an optional
# `- ` and an optional `key: `, and then optional node properties, starts with { or [; the match ends
# at that bracket. On that line a uses key sits after {, [ or , from the bracket on; on a line inside
# one, anywhere a key can.
flow_open="^($doc_start|[[:space:]]*(-[[:space:]]+)?([^[:space:]{[-][^:{[]*:[[:space:]]+)?)($props)*[{[]"
flow_open_key="[{[,][[:space:]]*($props)*$key"
flow_key="(^|[[:space:]{[,])($props)*$key"
flow_msg="uses in a flow mapping; write it as a block mapping (- uses: <ref> # vX.Y.Z)"
# Keys the scan cannot read as uses or not: an explicit key (? then whitespace or the line's end) and
# an alias as a key (*name, optional whitespace, then :), at line start (after any `- `) or after {,
# [ or , in a flow collection. normalize flags the third kind, a double-quoted key with a \ escape.
odd="(\?([[:space:]]|\$)|\*[^][:space:],{}[]+[[:space:]]*:)"
block_odd="^[[:space:]]*(-[[:space:]]+)?$odd"
flow_odd="[{[,][[:space:]]*$odd"
odd_msg="unreadable key (an explicit ? key, an alias key or an escaped \"…\" key); write the key plainly"
open_msg="quoted string not closed on its line; close it on this line or use a block scalar (| or >)"
# A block scalar indicator (| or >, with its flags) after a key or a bare `- `; group 1 ends at the
# parent column, the key's or the dash's.
scalar="^[|>][-+0-9]*\$"
keyed_scalar="^([[:space:]]*(-[[:space:]]+)?)[^[:space:]-][^:]*:[[:space:]]+[|>][-+0-9]*[[:space:]]*\$"
dash_scalar="^([[:space:]]*)-[[:space:]]+[|>][-+0-9]*[[:space:]]*\$"
# The next line holding more than a comment: its first non-blank character is not #.
content="^[[:space:]]*[^[:space:]#]"
# A quoted uses key (group 1 is the quoted word), a double-quoted string (with \ escapes) and a
# single-quoted one ('' escapes).
qkey="^(\"uses\"|'uses')[[:space:]]*:"
dq='^"([^"\\]|\\.)*"'
sq="^'([^']|'')*'"
# Where a node can start, at the end of the normalized text before it: after {, [ or , (then optional
# whitespace) or after : and whitespace; directly after a : that follows ] or }; and, once stripped,
# after the indicator - or ? and whitespace, or after node properties.
after_open="[{[,][[:space:]]*\$|:[[:space:]]+\$|[]}]:\$"
indicator="(^|[[:space:]])[-?][[:space:]]+\$"
after_props="(^|[[:space:]{[,])$props\$"

# node_start <prefix> -> 0 when a YAML node can start right after <prefix>, the normalized line so far.
# At the line's start, or after a document-start marker (doc_start), that is ctx (1 or 0); directly
# after a : that follows a quoted string it is yes.
node_start() {
  local p=$1
  while :; do
    [[ $p =~ ^($doc_start|[[:space:]]*)$ ]] && return $((1 - ctx))
    [[ $p =~ $after_open ]] && return 0
    [[ $p == *: ]] && ((${#p} == qend + 1)) && return 0
    if [[ $p =~ $indicator || $p =~ $after_props ]]; then
      p=${p:0:${#p}-${#BASH_REMATCH[0]}+${#BASH_REMATCH[1]}}
      continue
    fi
    return 1
  done
}

# normalize <line> -> sets norm: the line with a quoted uses key made bare, every other quoted string
# emptied to "", a verbatim tag (!<…>, up to its >) made !<>, and a comment (# at line start or after
# whitespace) cut off. A quote or a verbatim tag opens only where a node can start (node_start, reading
# ctx for the line's start); elsewhere it is plain text, as in YAML. Also sets unclosed when a string
# is not closed on the line (it is emptied to the line's end) and badkey when a double-quoted key
# holds a \ escape.
normalize() {
  local s=$1 pre m; norm='' qend=-2 unclosed='' badkey=''
  while :; do
    pre=${s%%[\"\'#\!]*}; norm+=$pre; s=${s:${#pre}}
    [ -z "$s" ] && return
    if [[ $s == '#'* ]]; then
      [[ -z $norm || $norm == *[[:space:]] ]] && return
      norm+='#'; s=${s:1}
    elif [[ $s == '!'* ]]; then
      m=''; [[ $s =~ ^$vtag ]] && m=${BASH_REMATCH[0]}
      if [[ -n $m ]] && node_start "$norm"; then norm+='!<>'; s=${s:${#m}}; else norm+='!'; s=${s:1}; fi
    elif ! node_start "$norm"; then norm+=${s:0:1}; s=${s:1}
    elif [[ $s =~ $qkey ]]; then norm+=uses; s=${s:${#BASH_REMATCH[1]}}; qend=${#norm}
    elif [[ $s =~ $dq || $s =~ $sq ]]; then
      m=${BASH_REMATCH[0]}; s=${s:${#m}}; norm+='""'; qend=${#norm}
      [[ $m == '"'*\\* && $s =~ ^[[:space:]]*: ]] && badkey=1
    else norm+='""'; unclosed=1; return
    fi
  done
}

# trim <text> -> sets trimmed: the text without its leading and trailing whitespace
trim() { trimmed=${1#"${1%%[![:space:]]*}"}; trimmed=${trimmed%"${trimmed##*[![:space:]]}"}; }

# unquote <value> -> the value with a leading "…" or '…' unwrapped when nothing inside it is whitespace,
# so only quotes around the action reference alone go: "<ref> # v1.0.0" keeps its quotes
unquote() { sed -E "s/^\"([^\"[:space:]]*)\"/\\1/; s/^'([^'[:space:]]*)'/\\1/" <<<"$1"; }

# pinned <value> -> 0 when the value, quoted or not, is a pinned action reference
pinned() { grep -qE "$pin" <<<"$(unquote "$1")"; }

# scan <workflow> -> one `<file>:<line>: <reason>` line per uses key it finds that is not pinned in block
# style, per key it cannot read and per quoted string not closed on its line. A line scan, not a YAML
# parser (a parser drops the version comment): it finds uses keys as workflows are written, not in YAML
# written to evade it (design.md "Known limits"). It reads the file into an array so a check can look ahead.
# Three states carry from line to line: an open block scalar, whose content it skips; an open flow
# collection, tracked by bracket depth from its opening bracket; and whether the collection's last line
# holding more than a comment ended where a node can start (pend), which is ctx for the next line.
scan() {
  local f=$1 name lines=() i j n raw lead v nv col bs=-1 depth=0 inside pend=1 ctx fo ft o c
  local norm qend unclosed badkey trimmed
  # a read loop, not mapfile: macOS ships bash 3.2
  name=$(basename "$f"); while IFS= read -r raw || [ -n "$raw" ]; do lines+=("${raw%$'\r'}"); done < "$f"
  for ((i = 0; i < ${#lines[@]}; i++)); do
    raw=${lines[i]}; n=$((i + 1)); lead=${raw%%[![:space:]]*}
    # a block scalar's content: blank lines and lines indented more than its parent column
    if ((bs >= 0)); then
      [[ $raw =~ ^[[:space:]]*$ ]] && continue
      ((${#lead} > bs)) && continue
      bs=-1
    fi
    ctx=1; ((depth > 0)) && ctx=$pend
    normalize "$raw"
    [[ -n $unclosed ]] && echo "$name:$n: $open_msg"
    # ft: the line's flow text, all of it inside a collection, from the opening bracket on the line that opens one
    inside=$depth fo='' ft=''
    if ((depth > 0)); then ft=$norm
    elif [[ $norm =~ $flow_open ]]; then fo=1; ft=${norm:${#BASH_REMATCH[0]}-1}
    fi
    if [[ -n $badkey || $norm =~ $block_odd || $ft =~ $flow_odd ]]; then echo "$name:$n: $odd_msg"; fi
    if ((inside > 0)); then [[ $ft =~ $flow_key ]] && echo "$name:$n: $flow_msg"
    elif [[ -n $fo ]]; then [[ $ft =~ $flow_open_key ]] && echo "$name:$n: $flow_msg"
    fi
    if ((inside > 0)) || [[ -n $fo ]]; then
      if [[ $norm =~ [^[:space:]] ]]; then if node_start "$norm "; then pend=1; else pend=0; fi; fi
      o=${ft//[^\{\[]/}; c=${ft//[^\}\]]/}; depth=$((inside + ${#o} - ${#c}))
      ((depth < 0)) && depth=0
      ((inside > 0)) && continue
    else
      [[ $norm =~ $keyed_scalar || $norm =~ $dash_scalar ]] && bs=${#BASH_REMATCH[1]}
    fi
    # a block line, the line that opens a flow collection included
    [[ $norm =~ $block_key ]] || continue
    col=${#BASH_REMATCH[1]}; trim "${norm#"${BASH_REMATCH[0]}"}"; nv=$trimmed
    # the same key on the raw line; when it does not match there, the key cannot be read
    if ! [[ $raw =~ $raw_key ]]; then echo "$name:$n: $odd_msg"; continue; fi
    trim "${raw#"${BASH_REMATCH[0]}"}"; v=$trimmed
    if [[ $nv =~ $scalar ]]; then
      # a block scalar: the ref is its first content line, the next non-blank one, a # line included
      for ((j = i + 1; j < ${#lines[@]}; j++)); do [[ ${lines[j]} =~ [^[:space:]] ]] && break; done
      trim "${lines[j]-}"
      echo "$name:$n: uses '$trimmed' is a block scalar, which cannot carry a version comment; write it on one line as <ref> # vX.Y.Z"
      continue
    elif [[ -z $nv ]]; then
      # no value on the key's line: the ref is the next line holding more than a comment, more indented
      for ((j = i + 1; j < ${#lines[@]}; j++)); do [[ ${lines[j]} =~ $content ]] && break; done
      v=${lines[j]-}; lead=${v%%[![:space:]]*}; trim "$v"; v=$trimmed
      if [[ -z $v ]] || ((${#lead} <= col)); then echo "$name:$n: uses has no value"; continue; fi
    fi
    if [[ ${v:0:1} == [\{\[] ]]; then
      echo "$name:$n: uses '$v' is a flow collection; uses takes one action reference, written on one line as <ref> # vX.Y.Z"
      continue
    fi
    case $(unquote "$v") in ./*|docker://*) continue ;; esac
    pinned "$v" || echo "$name:$n: uses '$v' is not a commit SHA with a # vX.Y.Z comment"
  done
}

# 1. the matcher rejects a tag, a SHA without its version comment, a major-only comment and a ref quoted
#    together with its comment, and accepts the pinned form, bare or quoted
sha=11d5960a326750d5838078e36cf38b85af677262
pinned 'actions/checkout@v4' && fail "matcher accepts a tag"
pinned '"actions/checkout@v4"' && fail "matcher accepts a quoted tag"
pinned "actions/checkout@$sha" && fail "matcher accepts a SHA without a version comment"
pinned "actions/checkout@$sha # v4" && fail "matcher accepts a major-only version comment"
pinned "actions/checkout@$sha # v4.4" && fail "matcher accepts a version comment without its patch number"
pinned "\"actions/checkout@$sha # v4.4.0" && fail "matcher accepts an unclosed quote"
pinned "\"actions/checkout@$sha # v4.4.0\"" && fail "matcher accepts a ref double-quoted together with its comment"
pinned "'actions/checkout@$sha # v4.4.0'" && fail "matcher accepts a ref single-quoted together with its comment"
pinned "actions/checkout@$sha # v4.4.0" || fail "matcher rejects a pinned SHA with its version comment"
pinned "\"actions/checkout@$sha\" # v4.4.0" || fail "matcher rejects a double-quoted pinned SHA"
pinned "'actions/checkout@$sha' # v4.4.0" || fail "matcher rejects a single-quoted pinned SHA"

# 2. the scan finds uses in a flow mapping (one line or several, on a `---` line too), under a quoted
#    key, with a space before its colon, after a tag (a verbatim !<…> one too, but not !< inside a plain
#    scalar) or anchor, with its ref on the next line (past a comment line) or as
#    a block scalar, quoted together with its comment, with no value or a flow collection as its value;
#    it fails keys it cannot read and a quoted string not closed on its line; and it passes the same
#    forms pinned in block style, and every line that only mentions uses (in a quoted value, a plain
#    scalar with an apostrophe, a comment or a block scalar's content)
temp_dir d
cat > "$d/bad.yml" <<EOF
steps:
  - {uses: actions/cache@v3}
  "uses": actions/a@v1
  'uses': actions/b@v1
  - "uses": actions/c@v1
  - 'uses': actions/d@v1
  - uses: >-
      actions/e@v1
  - uses : actions/f@v1
  - "uses" : actions/g@v1
  - uses:
      actions/h@v1
  - uses: "actions/i@$sha # v1.0.0"
  - uses: 'actions/i@$sha # v1.0.0'
  - {name: x,
    uses: actions/j@v1}
  - {name: y
    , uses: actions/k@v1}
  - run: |
    uses: actions/m@v1
  - uses:
  - name: after
  - {name: Bob's step, uses: actions/n@v1}
  - {name: Bob
    's step, uses: actions/q@v1, run: 'x'}
  a}b: {x: y,
    , uses: actions/r@v1}
  - {!!str uses: actions/t@v1}
  - uses:
      #actions/o@$sha # v1.0.0
      actions/o@v1
  - &s uses: actions/s@v1
  - uses: [actions/p@v1]
  - ? uses
    : actions/u@v1
  - "\x75ses": actions/v@v1
  - *k : actions/w@v1
  - !<tag:yaml.org,2002:str> uses: actions/y@v1
  - !<tag:yaml.org,2002:map> {uses: actions/z@v1}
  - {name: !<a]> n,
    id: i, uses: actions/aa@v1}
  - {name: a!<b, uses: actions/ab@v1>}
--- {on: push, jobs: {j: {runs-on: ubuntu-latest, steps: [{uses: actions/ac@v1}]}}}
--- !!map {uses: actions/ad@v1}
  - {name: "a
    b #c", uses: actions/x@v1}
EOF
# the quoted-string case stays last: the depth it leaves open would make every later case a flow mapping
grep -qF '"\x75ses"' "$d/bad.yml" || fail "the escaped key reached the fixture without its backslash"
out=$(scan "$d/bad.yml")
assert_eq "$(grep -c . <<<"$out")" 32 "scan of the bad fixture: expected 32 failures, got: $out"
for n in 2 16 18 23 25 27 28 39 41 42 43 44; do
  assert_contains "$out" "bad.yml:$n: uses in a flow mapping; write it as a block mapping"
done
for r in 3:actions/a@v1 4:actions/b@v1 5:actions/c@v1 6:actions/d@v1 9:actions/f@v1 10:actions/g@v1 \
         11:actions/h@v1 "13:\"actions/i@$sha # v1.0.0\"" "14:'actions/i@$sha # v1.0.0'" 20:actions/m@v1 \
         29:actions/o@v1 32:actions/s@v1 38:actions/y@v1; do
  assert_contains "$out" "bad.yml:${r%%:*}: uses '${r#*:}' is not a commit SHA"
done
assert_contains "$out" "bad.yml:7: uses 'actions/e@v1' is a block scalar"
assert_not_contains "$out" "'>-'" "a block scalar's failure names its indicator, not its ref: $out"
assert_contains "$out" "bad.yml:21: uses has no value"
assert_contains "$out" "bad.yml:33: uses '[actions/p@v1]' is a flow collection"
for n in 34 36 37; do
  assert_contains "$out" "bad.yml:$n: unreadable key"
done
assert_contains "$out" "bad.yml:45: quoted string not closed on its line"
assert_not_contains "$out" "bad.yml:46:" "a quoted string not closed on its line fails on its first line only: $out"
cat > "$d/good.yml" <<EOF
steps:
  - uses: actions/cache@$sha # v3.0.0
  "uses": actions/a@$sha # v1.0.0
  'uses': actions/b@$sha # v1.0.0
  - "uses": actions/c@$sha # v1.0.0
  - 'uses': "actions/d@$sha" # v1.0.0
  - uses : actions/f@$sha # v1.0.0
  - "uses" : actions/g@$sha # v1.0.0
  - uses:
      actions/h@$sha # v1.0.0
  - uses: ./local
  - uses: docker://alpine
  - run: echo "a, uses: b"
  - run: 'x {uses: y}'
  - with: {args: "a, uses: b"}
  # x, uses: y
  # - uses: actions/z@v1
  - name: a # x, uses: c
  - uses:
      # note
      actions/h@$sha # v1.0.0
  - &c uses: actions/c@$sha # v1.0.0
  - !<tag:yaml.org,2002:str> uses: actions/y@$sha # v1.0.0
  - name: Bob's step
  - with: {"a":"b, uses: c"}
  - run: |
      uses: actions/x@v1
      {uses: y}
      - uses: z
  - run: >-
      uses: actions/x@v1
      {uses: y}
      - uses: z
  - |
    uses: actions/x@v1
EOF
out=$(scan "$d/good.yml")
assert_eq "$out" "" "scan of the pinned fixture reports failures: $out"

# 3. every workflow's uses keys are pinned
files=("$ORCA_SRC"/.github/workflows/*.yml "$ORCA_SRC"/.github/workflows/*.yaml)
[ ${#files[@]} -gt 0 ] || fail "no workflow files under $ORCA_SRC/.github/workflows"
for f in "${files[@]}"; do
  while IFS= read -r m; do fail "$m"; done < <(scan "$f")
done

# 4. no workflow is triggered by pull_request_target: GitHub blocks that event on public repositories by default, so
#    its runs fail at startup. Comments may name it.
hits=$(grep -nE '^[^#]*pull_request_target' "${files[@]}")
assert_eq "$hits" "" "pull_request_target is blocked on public repositories; use pull_request: $hits"
