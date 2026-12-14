# Every `uses:` in .github/workflows names a 40-hex commit SHA and a `# vX.Y.Z` release comment (#170):
# a tag can be moved to other code, a commit cannot. Local actions (./…) and docker:// are exempt.
shopt -s nullglob

# A pinned value: owner/repo[/path]@<40-hex sha> followed by a # vMAJOR.MINOR.PATCH comment naming the
# exact release. The owner part takes no @, space or quote, so an unclosed quote is rejected.
pin="^[^@ \"']+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|\$)"
# The uses key, bare or quoted; as a block key (at line start or after `- `), or anywhere a key can sit
# (also after `{` or `,`, in a flow mapping). A block scalar indicator: | or >, its flags, a comment.
key="(uses|\"uses\"|'uses'):"
block_key="^[[:space:]]*(-[[:space:]]+)?$key"
any_key="(^[[:space:]]*(-[[:space:]]+)?|[{,][[:space:]]*)$key"
scalar="^[|>][-+0-9]*([[:space:]]+#.*)?[[:space:]]*\$"

# unquote <value> -> the value with a leading "…" or '…' around its action reference unwrapped
unquote() { sed -E "s/^\"([^\"]*)\"/\\1/; s/^'([^']*)'/\\1/" <<<"$1"; }

# pinned <value> -> 0 when the value, quoted or not, is a pinned action reference
pinned() { grep -qE "$pin" <<<"$(unquote "$1")"; }

# scan <workflow> -> one `<file>:<line>: <reason>` line per uses key that is not pinned in block style
scan() {
  local f=$1 name n line v ref; name=$(basename "$f")
  while IFS=: read -r n line; do
    if ! [[ $line =~ $block_key ]]; then
      echo "$name:$n: uses in a flow mapping; write it as a block mapping (- uses: <ref> # vX.Y.Z)"
      continue
    fi
    v=${line#"${BASH_REMATCH[0]}"}; v=${v#"${v%%[![:space:]]*}"}
    if [[ $v =~ $scalar ]]; then
      ref=$(sed -n "$((n + 1)),\$p" "$f" | grep -m1 -vE '^[[:space:]]*$' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
      echo "$name:$n: uses '$ref' is a block scalar, which cannot carry a version comment; write it on one line as <ref> # vX.Y.Z"
      continue
    fi
    case $(unquote "$v") in ./*|docker://*) continue ;; esac
    pinned "$v" || echo "$name:$n: uses '$v' is not a commit SHA with a # vX.Y.Z comment"
  done < <(grep -nE "$any_key" "$f")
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

# 2. the scan finds uses in a flow mapping (one line or several), under a quoted key, with a space
#    before its colon, with its ref on the next line or as a block scalar, quoted together with its
#    comment, or with no value; and it passes the same forms pinned in block style, and every line that
#    only mentions uses (in a quoted value, a comment or a block scalar's content)
d=$(mktemp -d)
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
EOF
out=$(scan "$d/bad.yml")
assert_eq "$(grep -c . <<<"$out")" 15 "scan of the bad fixture: expected 15 failures, got: $out"
for n in 2 16 18; do
  assert_contains "$out" "bad.yml:$n: uses in a flow mapping; write it as a block mapping"
done
for r in 3:actions/a@v1 4:actions/b@v1 5:actions/c@v1 6:actions/d@v1 9:actions/f@v1 10:actions/g@v1 \
         11:actions/h@v1 "13:\"actions/i@$sha # v1.0.0\"" "14:'actions/i@$sha # v1.0.0'" 20:actions/m@v1; do
  assert_contains "$out" "bad.yml:${r%%:*}: uses '${r#*:}' is not a commit SHA"
done
assert_contains "$out" "bad.yml:7: uses 'actions/e@v1' is a block scalar"
assert_not_contains "$out" "'>-'" "a block scalar's failure names its indicator, not its ref: $out"
assert_contains "$out" "bad.yml:21: uses has no value"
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
