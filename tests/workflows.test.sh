# Every `uses:` in .github/workflows names a 40-hex commit SHA and a `# vX.Y.Z` release comment (#170):
# a tag can be moved to other code, a commit cannot. Local actions (./…) and docker:// are exempt.
shopt -s nullglob

# unquote <value> -> the value with a leading "…" or '…' around its action reference unwrapped
unquote() { sed -E "s/^\"([^\"]*)\"/\\1/; s/^'([^']*)'/\\1/" <<<"$1"; }

# pinned <value> -> 0 when the value, quoted or not, is owner/repo[/path]@<40-hex sha> followed by a
# # vMAJOR.MINOR.PATCH comment naming the exact release
pinned() {
  grep -qE '^[^@ "'"'"']+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|$)' <<<"$(unquote "$1")"
}

# 1. the matcher rejects a tag, a SHA without its version comment and a major-only comment, and accepts
#    the pinned form, bare or quoted
sha=11d5960a326750d5838078e36cf38b85af677262
pinned 'actions/checkout@v4' && fail "matcher accepts a tag"
pinned '"actions/checkout@v4"' && fail "matcher accepts a quoted tag"
pinned "actions/checkout@$sha" && fail "matcher accepts a SHA without a version comment"
pinned "actions/checkout@$sha # v4" && fail "matcher accepts a major-only version comment"
pinned "actions/checkout@$sha # v4.4" && fail "matcher accepts a version comment without its patch number"
pinned "\"actions/checkout@$sha # v4.4.0" && fail "matcher accepts an unclosed quote"
pinned "actions/checkout@$sha # v4.4.0" || fail "matcher rejects a pinned SHA with its version comment"
pinned "\"actions/checkout@$sha\" # v4.4.0" || fail "matcher rejects a double-quoted pinned SHA"
pinned "'actions/checkout@$sha' # v4.4.0" || fail "matcher rejects a single-quoted pinned SHA"

# 2. every workflow's uses: lines are pinned
files=("$ORCA_SRC"/.github/workflows/*.yml "$ORCA_SRC"/.github/workflows/*.yaml)
[ ${#files[@]} -gt 0 ] || fail "no workflow files under $ORCA_SRC/.github/workflows"
for f in "${files[@]}"; do
  while IFS=: read -r n line; do
    v=$(sed -E 's/^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*//' <<<"$line")
    case $(unquote "$v") in ./*|docker://*) continue ;; esac
    pinned "$v" || fail "$(basename "$f"):$n: uses '$v' is not a commit SHA with a # vX.Y.Z comment"
  done < <(grep -nE '^[[:space:]]*(-[[:space:]]+)?uses:' "$f")
done
