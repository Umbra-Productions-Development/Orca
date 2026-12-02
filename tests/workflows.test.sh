# Every `uses:` in .github/workflows names a 40-hex commit SHA and a `# v…` version comment (#170):
# a tag can be moved to other code, a commit cannot. Local actions (./…) and docker:// are exempt.
shopt -s nullglob

# pinned <value> -> 0 when the value is owner/repo[/path]@<40-hex sha> followed by a # v… comment
pinned() { grep -qE '^[^@ ]+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]' <<<"$1"; }

# 1. the matcher rejects a tag and a SHA without its version comment, and accepts the pinned form
pinned 'actions/checkout@v4' && fail "matcher accepts a tag"
pinned 'actions/checkout@11d5960a326750d5838078e36cf38b85af677262' && fail "matcher accepts a SHA without a version comment"
pinned 'actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0' || fail "matcher rejects a pinned SHA with its version comment"

# 2. every workflow's uses: lines are pinned
files=("$ORCA_SRC"/.github/workflows/*.yml "$ORCA_SRC"/.github/workflows/*.yaml)
[ ${#files[@]} -gt 0 ] || fail "no workflow files under $ORCA_SRC/.github/workflows"
for f in "${files[@]}"; do
  while IFS=: read -r n line; do
    v=$(sed -E 's/^[[:space:]]*(-[[:space:]]+)?uses:[[:space:]]*//' <<<"$line")
    case $v in ./*|docker://*) continue ;; esac
    pinned "$v" || fail "$(basename "$f"):$n: uses '$v' is not a commit SHA with a # v… comment"
  done < <(grep -nE '^[[:space:]]*(-[[:space:]]+)?uses:' "$f")
done
