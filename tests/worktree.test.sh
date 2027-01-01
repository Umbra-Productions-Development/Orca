# orca-lc worktree up/down (git path; lib.sh sets HERDR_ENV=0)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
cfg='{"project":"p","gate":"true","ports":["web","db"]}'

# Ports: a trailing number gives its slot; an id without one hashes to a fixed slot (cksum of the uppercased id)
r=$(new_repo "$cfg"); d=$(dirname "$r")
out=$(cd "$r" && orca-lc worktree up abc-7 2>&1)
assert_contains "$out" "ports WEB_PORT=3070 DB_PORT=3071"
h=$(( $(printf INFRA | cksum | cut -d' ' -f1) % 100 * 10 + 3000 ))
out=$(cd "$r" && orca-lc worktree up infra 2>&1)
assert_contains "$(cat "$d/INFRA/.env.local")" "WEB_PORT=$h"
assert_contains "$(cat "$d/INFRA/.env.local")" "DB_PORT=$((h+1))"
assert_contains "$out" "ports WEB_PORT=$h DB_PORT=$((h+1))"
assert_eq "$(cd "$r" && orca-lc worktree up InFrA 2>&1 | grep -o 'ports.*')" "ports WEB_PORT=$h DB_PORT=$((h+1))" "hashed ports not deterministic across case"

# .env.local is excluded, idempotently
assert_eq "$(git -C "$d/INFRA" status --porcelain)" "" ".env.local shows in git status"
assert_eq "$(grep -cx .env.local "$(git -C "$d/INFRA" rev-parse --path-format=absolute --git-path info/exclude)")" 1

# --stack refuses up front when stackUp is unset or its command missing / not executable
r=$(new_repo "$cfg"); d=$(dirname "$r")
out=$(cd "$r" && orca-lc worktree up S-1 --stack 2>&1); assert_status $? 1
assert_contains "$out" "needs stackUp"; [ ! -e "$d/S-1" ] || fail "worktree created despite missing stackUp"
r=$(new_repo '{"project":"p","gate":"true","stackUp":"./scripts/up.sh"}'); d=$(dirname "$r")
out=$(cd "$r" && orca-lc worktree up S-2 --stack 2>&1); assert_status $? 1
assert_contains "$out" "'./scripts/up.sh' is missing or not executable"; [ ! -e "$d/S-2" ] || fail "worktree created despite missing stack script"
git -C "$r" show-ref -q --verify refs/heads/s-2/work && fail "branch created despite missing stack script"
mkdir -p "$r/scripts"; printf '#!/bin/sh\necho "up $ORCA_TICKET"\necho "in $ORCA_WORKTREE"\n' > "$r/scripts/up.sh"
out=$(cd "$r" && orca-lc worktree up S-3 --stack 2>&1); assert_status $? 1 "non-executable stack script accepted"
chmod +x "$r/scripts/up.sh"; git -C "$r" add scripts; git -C "$r" commit -qm stack; git -C "$r" push -q origin main
out=$(cd "$r" && orca-lc worktree up S-4 --stack 2>&1); assert_status $? 0
assert_contains "$out" "up s-4"; assert_contains "$out" "stack up"
assert_contains "$out" "in $(native "$d")/S-4"
r=$(new_repo '{"project":"p","gate":"true","stackUp":"FOO=1 nosuchcmd-orca"}')
out=$(cd "$r" && orca-lc worktree up S-6 --stack 2>&1); assert_status $? 1; assert_contains "$out" "'nosuchcmd-orca' is missing"

# ORCA_TICKET is the lowercase ticket in stackUp, migrateCommand and stackDown, whatever case was typed
stackcfg='{"project":"p","gate":"true","stackUp":"./scripts/up.sh","migrateCommand":"./scripts/migrate.sh","stackDown":"./scripts/down.sh"}'
stack_repo() { local r; r=$(new_repo "$stackcfg"); mkdir -p "$r/scripts"
  for k in up migrate down; do printf '#!/bin/sh\necho "%s $ORCA_TICKET"\n' "$k" > "$r/scripts/$k.sh"; chmod +x "$r/scripts/$k.sh"; done
  git -C "$r" add scripts; git -C "$r" commit -qm stack; git -C "$r" push -q origin main; echo "$r"; }
r=$(stack_repo)
out=$(cd "$r" && orca-lc worktree up abc-1 --stack 2>&1); assert_status $? 0
assert_contains "$out" "up abc-1"; assert_contains "$out" "migrate abc-1"
out=$(cd "$r" && orca-lc worktree down ABC-1 --force 2>&1); assert_status $? 0
assert_contains "$out" "down abc-1"
r=$(stack_repo)
out=$(cd "$r" && orca-lc worktree up ABC-1 --stack 2>&1); assert_status $? 0
assert_contains "$out" "up abc-1"; assert_contains "$out" "migrate abc-1"

# --stack whose command fails after creation: says what exists, how to retry or tear down, exits non-zero
r=$(new_repo '{"project":"p","gate":"true","stackUp":"false"}'); d=$(dirname "$r")
out=$(cd "$r" && orca-lc worktree up S-7 --stack 2>&1); assert_status $? 1
assert_contains "$out" "stackUp failed"
assert_contains "$out" "worktree $(native "$d")/S-7 on s-7/work"
assert_contains "$out" "orca-lc worktree up S-7 --stack"
assert_contains "$out" "orca-lc worktree down S-7 --force"
[ -d "$d/S-7" ] || fail "worktree missing after stackUp failure"

# Branches: an existing local branch is reused, a remote one tracked; the real branch is printed
r=$(new_repo "$cfg"); d=$(dirname "$r")
git -C "$r" branch b-1/work; git -C "$r" commit -q --allow-empty -m ahead; git -C "$r" branch -f b-1/work HEAD; git -C "$r" reset -q --hard HEAD~1
out=$(cd "$r" && orca-lc worktree up B-1 2>&1); assert_status $? 0
assert_contains "$out" "on b-1/work"; assert_eq "$(git -C "$d/B-1" log -1 --format=%s)" ahead
git -C "$r" checkout -q -b feat/remote; git -C "$r" commit -q --allow-empty -m remote; git -C "$r" push -q origin feat/remote
git -C "$r" checkout -q main; git -C "$r" branch -qD feat/remote; git -C "$r" update-ref -d refs/remotes/origin/feat/remote
out=$(cd "$r" && orca-lc worktree up B-2 feat/remote 2>&1); assert_status $? 0
assert_contains "$out" "on feat/remote"; assert_eq "$(git -C "$d/B-2" log -1 --format=%s)" remote
assert_eq "$(git -C "$d/B-2" rev-parse --abbrev-ref '@{upstream}')" origin/feat/remote
out=$(cd "$r" && orca-lc worktree up B-3 2>&1); assert_contains "$out" "on b-3/work"
assert_eq "$(git -C "$d/B-3" branch --show-current)" b-3/work

# From a linked worktree: new worktrees sit next to the main checkout and link to its files; down finds them
r=$(new_repo '{"project":"p","gate":"true","linkPaths":[".secret"]}'); d=$(dirname "$r")
echo s > "$r/.secret"; mkdir -p "$d/nest"; git -C "$r" worktree add -q -b lnk "$d/nest/L"
out=$(cd "$d/nest/L" && orca-lc worktree up L-1 2>&1); assert_status $? 0
[ -d "$d/L-1" ] || fail "worktree not next to the main checkout: $out"; [ ! -e "$d/nest/L-1" ] || fail "worktree next to the linked one"
# Git Bash without native symlinks makes ln -s copy: nothing to readlink there, so the link assert is skipped.
if ln -s "$r/.secret" "$d/probe" 2>/dev/null && [ -L "$d/probe" ]; then
  assert_eq "$(native "$(readlink "$d/L-1/.secret")")" "$(native "$r/.secret")"
else echo "  SKIP: ln -s copies here (no native symlinks); linkPaths link assert skipped"; fi
out=$(cd "$d/nest/L" && orca-lc worktree down L-1 --force 2>&1); assert_status $? 0
[ ! -e "$d/L-1" ] || fail "down left $d/L-1: $out"

# down removes .orca only when it is the link up made; a committed .orca directory stays. The worktree is
# locked so `git worktree remove --force` keeps it and .orca can be inspected; git's own "cannot remove a
# locked working tree" is why the assert names rm's message.
r=$(new_repo "$cfg"); d=$(dirname "$r")
(cd "$r" && orca-lc worktree up W-1 >/dev/null 2>&1); git -C "$r" worktree lock "$d/W-1"
out=$(cd "$r" && orca-lc worktree down W-1 --force 2>&1)
assert_not_contains "$out" "rm: cannot remove"
[ -d "$d/W-1/.orca" ] && [ ! -L "$d/W-1/.orca" ] || fail "down touched the committed .orca: $out"
[ -f "$d/W-1/.orca/config.json" ] || fail "committed .orca/config.json gone after down"
r=$(new_repo "$cfg"); d=$(dirname "$r")
git -C "$r" rm -r -q --cached .orca; echo .orca/ >> "$r/.gitignore"
git -C "$r" add .gitignore; git -C "$r" commit -qm "untrack .orca"; git -C "$r" push -q origin main
(cd "$r" && orca-lc worktree up W-2 >/dev/null 2>&1)
if [ -L "$d/W-2/.orca" ]; then
  git -C "$r" worktree lock "$d/W-2"
  out=$(cd "$r" && orca-lc worktree down W-2 --force 2>&1)
  assert_not_contains "$out" "rm: cannot remove"
  [ ! -e "$d/W-2/.orca" ] && [ ! -L "$d/W-2/.orca" ] || fail "down left the .orca link: $out"
  [ -f "$r/.orca/config.json" ] || fail "down removed the main checkout's .orca/config.json"
elif ! { ln -s "$r/.gitignore" "$d/probe" 2>/dev/null && [ -L "$d/probe" ]; }; then
  echo "  SKIP: ln -s copies here (no native symlinks); .orca link teardown asserts skipped"
else fail "up did not link .orca"; fi

# envFiles and linkPaths entries are literal paths: a space does not split one, a glob character does not
# expand against the directory up runs in. Decoys x.env and x.local would match the old glob expansion.
# An empty entry is skipped: it would name the worktree root, and the entries after it still apply.
r=$(new_repo '{"project":"p","gate":"true","envFiles":["my app.env","","*.env"],"linkPaths":["my dir/conf","","*.local"]}'); d=$(dirname "$r")
mkdir -p "$r/my dir"
for f in "my app.env" "*.env" x.env "my dir/conf" "*.local" x.local; do echo "$f" > "$r/$f"; done
out=$(cd "$r" && orca-lc worktree up LIT-1 2>&1); assert_status $? 0
assert_not_contains "$out" "is a real file" "an empty linkPaths entry was not skipped: $out"
[ -f "$d/LIT-1/my app.env" ] || fail "envFiles entry with a space not copied: $out"
[ -f "$d/LIT-1/*.env" ] || fail "envFiles entry '*.env' not copied as a literal path: $out"
[ ! -e "$d/LIT-1/x.env" ] || fail "envFiles '*.env' expanded to x.env"
[ ! -e "$d/LIT-1/x.local" ] && [ ! -L "$d/LIT-1/x.local" ] || fail "linkPaths '*.local' expanded to x.local"
if ln -s "$r/x.env" "$d/probe-lit" 2>/dev/null && [ -L "$d/probe-lit" ]; then
  assert_eq "$(native "$(readlink "$d/LIT-1/my dir/conf")")" "$(native "$r/my dir/conf")" "linkPaths entry with a space not linked"
  assert_eq "$(native "$(readlink "$d/LIT-1/*.local")")" "$(native "$r/*.local")" "linkPaths entry '*.local' not linked as a literal path"
  # Locked so `git worktree remove --force` keeps it and down's link removal can be inspected.
  git -C "$r" worktree lock "$d/LIT-1"
  out=$(cd "$r" && orca-lc worktree down LIT-1 --force 2>&1)
  [ ! -e "$d/LIT-1/my dir/conf" ] && [ ! -L "$d/LIT-1/my dir/conf" ] || fail "down left the 'my dir/conf' link: $out"
  [ ! -e "$d/LIT-1/*.local" ] && [ ! -L "$d/LIT-1/*.local" ] || fail "down left the '*.local' link: $out"
  [ -f "$d/LIT-1/my app.env" ] || fail "down removed the copied env file: $out"
  [ -f "$d/LIT-1/*.env" ] || fail "down removed the copied '*.env' file: $out"
else echo "  SKIP: ln -s copies here (no native symlinks); literal linkPaths link and down asserts skipped"; fi

# down stops when git cannot remove the worktree (#138): a lock keeps it, so down says so and exits 1
r=$(new_repo "$cfg"); d=$(dirname "$r")
(cd "$r" && orca-lc worktree up K-1 >/dev/null 2>&1); git -C "$r" worktree lock "$d/K-1"
out=$(cd "$r" && orca-lc worktree down K-1 --force 2>&1); assert_status $? 1 "down of a locked worktree: $out"
assert_contains "$out" "cannot remove a locked working tree"; assert_contains "$out" "kept"
assert_not_contains "$out" "torn down"
[ -d "$d/K-1" ] || fail "locked worktree gone after down"
git -C "$r" show-ref -q --verify refs/heads/k-1/work || fail "branch deleted though the worktree was kept"

# The same lock in a repo with many worktrees: `git worktree list --porcelain` runs well past 4 KB, where
# `| grep -q` exits on its match and git dies of SIGPIPE, so a pipefail read of the list fails though the
# worktree is still registered. down must still say kept, not partial. K-1 comes first so its line is early.
r=$(new_repo "$cfg"); d=$(dirname "$r")
(cd "$r" && orca-lc worktree up K-1 >/dev/null 2>&1); git -C "$r" worktree lock "$d/K-1"
for i in $(seq 200); do git -C "$r" worktree add -q --detach "$d/many-$i" >/dev/null 2>&1; done
[ "$(git -C "$r" worktree list --porcelain | wc -c)" -gt 8192 ] || fail "worktree list not past 8 KB"
out=$(cd "$r" && orca-lc worktree down K-1 --force 2>&1); assert_status $? 1 "down of a locked worktree among many: $out"
assert_contains "$out" "kept"; assert_not_contains "$out" "partial"
[ -d "$d/K-1" ] || fail "locked worktree among many gone after down"

# A partial removal: git deletes what it can, drops the registration and fails (a file it cannot unlink in a
# read-only directory). A rerun cannot work, so down says the leftovers are cleaned by hand, not "kept".
if [ "$(id -u)" = 0 ]; then echo "  SKIP: root ignores the read-only directory; partial removal asserts skipped"
else
  r=$(new_repo "$cfg"); d=$(dirname "$r")
  (cd "$r" && orca-lc worktree up P-1 >/dev/null 2>&1); mkdir "$d/P-1/ro"; echo x > "$d/P-1/ro/f"; chmod a-w "$d/P-1/ro"
  out=$(cd "$r" && orca-lc worktree down P-1 --force 2>&1); assert_status $? 1 "down with a partial removal: $out"
  chmod u+w "$d/P-1/ro"
  assert_contains "$out" "partial"; assert_contains "$out" "$(native "$d")/P-1"; assert_contains "$out" "by hand"
  assert_contains "$out" "p-1/work"
  assert_not_contains "$out" "kept"; assert_not_contains "$out" "torn down"
  git -C "$r" show-ref -q --verify refs/heads/p-1/work || fail "branch deleted after a partial removal"
fi

# down refuses a directory at the ticket's path that is not a worktree of this repo (an independent clone),
# with --force too, before stackDown and before any link in it is removed.
nwcfg='{"project":"p","gate":"true","stackDown":"echo down-ran","linkPaths":["shared.local"]}'
r=$(new_repo "$nwcfg"); d=$(dirname "$r"); echo shared > "$r/shared.local"
git clone -q "$r" "$d/N-1"; echo mine > "$d/N-1/mine"
nlinks=1; ln -s "$r/shared.local" "$d/N-1/shared.local" 2>/dev/null && [ -L "$d/N-1/shared.local" ] || nlinks=0
out=$(cd "$r" && orca-lc worktree down N-1 --force 2>&1); assert_status $? 1 "down of an independent clone: $out"
assert_contains "$out" "not a worktree of this repo"
assert_not_contains "$out" "by hand"; assert_not_contains "$out" "torn down"; assert_not_contains "$out" "down-ran"
[ -f "$d/N-1/mine" ] && [ -d "$d/N-1/.git" ] || fail "down touched the independent clone: $out"
[ -e "$d/N-1/.orca" ] || fail "down removed the clone's .orca: $out"
[ $nlinks = 0 ] || [ -L "$d/N-1/shared.local" ] || fail "down removed a link in the independent clone: $out"
[ "$(git -C "$d/N-1" branch --show-current)" = "$(git -C "$r" branch --show-current)" ] || fail "down changed the clone's branch"

# down stops when stackDown fails (#197), before removing anything; --ignore-stack-failure tears down anyway
# new_repo commits .orca, a real directory down never unlinks, so a linkPaths entry is the link that shows
# whether down dropped links before stackDown.
failcfg='{"project":"p","gate":"true","stackDown":"echo down-ran; exit 3","linkPaths":["shared.local"]}'
r=$(new_repo "$failcfg"); d=$(dirname "$r"); echo shared > "$r/shared.local"
(cd "$r" && orca-lc worktree up F-1 >/dev/null 2>&1)
links=1; if [ -L "$d/F-1/shared.local" ]; then :
elif ln -s "$r/README" "$d/probe-f" 2>/dev/null && [ -L "$d/probe-f" ]; then fail "up did not link shared.local"
else links=0; echo "  SKIP: ln -s copies here (no native symlinks); stackDown-failure link assert skipped"; fi
out=$(cd "$r" && orca-lc worktree down F-1 --force 2>&1); assert_status $? 1 "down with a failing stackDown: $out"
assert_contains "$out" "down-ran"; assert_contains "$out" "stackDown failed"; assert_contains "$out" "--ignore-stack-failure"
assert_contains "$out" "orca-lc worktree down F-1 --force --ignore-stack-failure"
assert_not_contains "$out" "torn down"
[ -d "$d/F-1" ] || fail "worktree removed though stackDown failed"
[ -e "$d/F-1/.orca" ] || fail ".orca removed though stackDown failed"
[ $links = 0 ] || [ -L "$d/F-1/shared.local" ] || fail "linkPaths link removed though stackDown failed: $out"
git -C "$r" show-ref -q --verify refs/heads/f-1/work || fail "branch deleted though stackDown failed"
for flags in "--force --ignore-stack-failure" "--ignore-stack-failure --force"; do
  r=$(new_repo "$failcfg"); d=$(dirname "$r")
  (cd "$r" && orca-lc worktree up F-2 >/dev/null 2>&1)
  # shellcheck disable=SC2086
  out=$(cd "$r" && orca-lc worktree down F-2 $flags 2>&1); assert_status $? 0 "down $flags: $out"
  assert_contains "$out" "WARNING: stackDown failed"; assert_contains "$out" "echo down-ran; exit 3"
  assert_contains "$out" "torn down F-2"
  [ ! -e "$d/F-2" ] || fail "down $flags left $d/F-2"
done

# down refuses a detached HEAD without --force (#210), before asking gh; with --force it tears down, keeping branches
export GH_STUB; temp_dir GH_STUB; PATH="$ORCA_SRC/tests/stub:$PATH"
echo '[{"number":1,"headRefName":"other","baseRefName":"main","state":"MERGED"}]' > "$GH_STUB/prs.json"
# detached <repo> <dir> <ticket>: brings up <ticket>'s worktree from <repo> and leaves it on a detached HEAD.
detached() { (cd "$1" && orca-lc worktree up "$3" >/dev/null 2>&1)
  git -C "$2/$3" commit -q --allow-empty -m only-here; echo x > "$2/$3/untracked"; git -C "$2/$3" checkout -q --detach; }
r=$(new_repo "$cfg"); d=$(dirname "$r"); detached "$r" "$d" H-1
out=$(cd "$r" && orca-lc worktree down H-1 2>&1); assert_status $? 1 "down on a detached HEAD: $out"
assert_contains "$out" "detached HEAD"
[ -f "$d/H-1/untracked" ] || fail "detached worktree removed without --force"
# tests/stub/gh logs each call as `echo "$*"`, so an empty --head logs as "--head" followed by two spaces, or by one or none as the last argument.
grep -qE 'pr list.*--head( ( |--)|$| $)' "$GH_STUB/calls" 2>/dev/null && fail "gh pr list called with an empty --head: $(cat "$GH_STUB/calls")"
r=$(new_repo "$cfg"); d=$(dirname "$r"); detached "$r" "$d" H-2
out=$(cd "$r" && orca-lc worktree down H-2 --force 2>&1); assert_status $? 0 "down --force on a detached HEAD: $out"
assert_contains "$out" "torn down H-2"; assert_not_contains "$out" "local branch"
[ ! -e "$d/H-2" ] || fail "down --force left $d/H-2"
git -C "$r" show-ref -q --verify refs/heads/h-2/work || fail "down --force on a detached HEAD deleted the branch"

# down rejects an unknown flag, touching nothing
r=$(new_repo "$cfg"); d=$(dirname "$r")
(cd "$r" && orca-lc worktree up X-1 >/dev/null 2>&1)
out=$(cd "$r" && orca-lc worktree down X-1 --bogus 2>&1); assert_status $? 2 "down --bogus: $out"
assert_contains "$out" "worktree down <ticket> [--force] [--ignore-stack-failure]"
[ -d "$d/X-1" ] && [ -e "$d/X-1/.orca" ] || fail "down --bogus touched the worktree"
