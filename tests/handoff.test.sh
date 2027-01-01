# orca-lc handoffs: one ticket case, archive without overwrite, one live handoff per ticket and role (#31)
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
lc="$ORCA_SRC/bin/orca-lc"
temp_dir repo
git -C "$repo" init -q && mkdir "$repo/.orca" && echo '{}' >"$repo/.orca/config.json"
cd "$repo" || exit 1
h="$repo/.orca/handoffs"

check() { eval "$2" || fail "$1"; }
# as <session> <orca-lc args>: run as a session with its own session id and pane, so its identity is its own
as() { local s="$1"; shift; HERDR_PANE_ID="pane-$s" CLAUDE_SESSION_ID="$s" "$lc" "$@"; }
for s in s1 s2 s3 s4; do HERDR_PANE_ID="pane-$s" CLAUDE_SESSION_ID="$s" "$lc" name --set >/dev/null; done

# One ticket case
f=$(as s1 handoff write ABC-1 apply)
check "write keys the ticket in lower case" '[ "$(dirname "$f")" = "$h/abc-1" ]'
check "mixed-case ticket reads its handoff" 'as s2 handoff read Abc-1 apply | grep -q "^ticket: abc-1$"'
check "read archived it" '[ -z "$(ls "$h/abc-1"/*.md 2>/dev/null)" ] && [ -n "$(ls "$h/abc-1/archive"/*.md)" ]'

mkdir -p "$h/ABC-2/archive" "$h/abc-2/archive"
printf -- '---\nticket: ABC-2\nrole: apply\nwritten: 2026-01-01T10:00:00\nby: old\nconsumed-by:\n---\n\nlegacy\n' >"$h/ABC-2/apply-2026-01-01.md"
echo kept-upper >"$h/ABC-2/archive/x.md"; echo kept-lower >"$h/abc-2/archive/x.md"
check "read finds a handoff in a legacy upper-case folder" 'as s2 handoff read abc-2 apply | grep -q legacy'
check "legacy folder folded into the lower-case one" '[ ! -e "$h/ABC-2" ]'
check "folding keeps both same-named files" '[ "$(cat "$h/abc-2/archive"/x*.md | sort | tr "\n" " ")" = "kept-lower kept-upper " ]'
check "archive name is role, date, time of writing" '[ -f "$h/abc-2/archive/apply-2026-01-01-100000.md" ]'

as s1 inbox send XYZ-9 hello >/dev/null
check "mixed-case inbox drains" 'as s2 inbox read xyz-9 | grep -q hello'

# Same-day handoffs all survive the archive
for i in 1 2 3; do
  as s1 handoff write ABC-3 review >/dev/null || fail "write $i"
  as s2 handoff read ABC-3 review >/dev/null || fail "read $i"
done
check "three same-day handoffs all in the archive" '[ "$(ls "$h/abc-3/archive" | grep -cE "^review-[0-9]{4}-[0-9]{2}-[0-9]{2}-[0-9]{6}(-[0-9]+)?\.md$")" = 3 ]'

# One live handoff per ticket and role
as s1 handoff write ABC-4 apply >/dev/null
check "another session's write is refused" '! as s2 handoff write ABC-4 apply 2>/dev/null'
check "the writing session may write again" 'as s1 handoff write abc-4 apply >/dev/null'
check "a rewrite leaves one live handoff" '[ "$(ls "$h/abc-4"/apply-*.md | wc -l)" = 1 ]'
check "another role is not blocked" 'as s2 handoff write ABC-4 review >/dev/null'
check "--as writes anyway and records the name" 'grep -q "^as: orch$" "$(as s2 handoff write ABC-4 apply --as orch)"'
check "--as leaves one live handoff" '[ "$(ls "$h/abc-4"/apply-*.md | wc -l)" = 1 ]'
as s3 handoff read ABC-4 apply >/dev/null
check "once consumed, another session may write" 'as s2 handoff write ABC-4 apply >/dev/null'

# Takeover clears the block: s1 writes, s2 takes over with --as, one read frees the role for s3
as s1 handoff write ABC-6 apply >/dev/null; as s2 handoff write ABC-6 apply --as orch >/dev/null; as s3 handoff read ABC-6 apply >/dev/null
check "after --as and one read, another session may write" 'as s3 handoff write ABC-6 apply >/dev/null'

# A session with no id is told to pass --as
HERDR_PANE_ID=pane-none "$lc" handoff write ABC-7 apply >/dev/null
e=$(HERDR_PANE_ID=pane-none "$lc" handoff write ABC-7 apply 2>&1 >/dev/null)
check "no identity: refused with a pointer to --as" '[[ $e == *"no identity for this session, pass --as"* ]]'

# Without a working flock nothing is written
temp_dir nf; printf '#!/bin/sh\nexit 127\n' >"$nf/flock"; chmod +x "$nf/flock"
check "a failed flock refuses the write" '! PATH="$nf:$PATH" as s1 handoff write ABC-8 apply 2>/dev/null && [ -z "$(ls "$h/abc-8"/*.md 2>/dev/null)" ]'
rm -rf "$nf"

# A case-variant name that is the same folder (a case-insensitive filesystem) is not folded into itself
f=$(as s1 handoff write ABC-9 apply); ln -s abc-9 "$h/ABC-9"
as s1 handoff list >/dev/null; as s1 handoff list >/dev/null
check "same-folder case variant is left alone" '[ -f "$f" ] && [ "$(ls "$h/abc-9"/*.md | wc -l)" = 1 ] && [ -L "$h/ABC-9" ]'
rm "$h/ABC-9"

# A held lock makes the write wait: the holder marks its release, so a write that did not wait finds no mark
if command -v flock >/dev/null; then
  mkdir -p "$h/abc-5"; rel="$repo/released-5"
  ( exec 9>"$h/abc-5/.lock"; flock 9; touch "$repo/held-5"; sleep 1; touch "$rel" ) &
  for _ in $(seq 50); do [ -e "$repo/held-5" ] && break; sleep 0.1; done
  f=$(as s3 handoff write ABC-5 apply 2>/dev/null)
  check "flock: a write waits for the held lock, then lands" '[ -e "$rel" ] && [ -f "$f" ]'
  wait
fi

# Without flock on PATH the mkdir lock still serialises writes, and is removed afterwards
temp_dir nf; IFS=: read -ra dirs <<<"$PATH"
for dd in "${dirs[@]}"; do for x in "$dd"/*; do n=$(basename "$x"); [ "$n" = flock ] || [ -e "$nf/$n" ] || ln -s "$x" "$nf/$n" 2>/dev/null; done; done
check "fallback PATH has no flock" '! PATH="$nf" command -v flock >/dev/null'
mkdir -p "$h/abc-10/.lock.d"; rel="$repo/released-10"
( sleep 1; touch "$rel"; rm -rf "$h/abc-10/.lock.d" ) &
f=$(PATH="$nf" as s3 handoff write ABC-10 apply 2>/dev/null)
check "mkdir lock: a write waits for the held lock, then lands" '[ -e "$rel" ] && [ -f "$f" ]'
wait
check "mkdir lock is released" '[ ! -e "$h/abc-10/.lock.d" ]'
# A lock left by a killed holder (its pid gone) is reclaimed rather than waited out
sh -c 'exit 0' & dead=$!; wait "$dead"
mkdir -p "$h/abc-11/.lock.d"; echo "$dead" >"$h/abc-11/.lock.d/pid"
f=$(PATH="$nf" as s3 handoff write ABC-11 apply 2>/dev/null)
check "mkdir lock: a dead holder's lock is reclaimed" '[ -f "$f" ] && [ ! -e "$h/abc-11/.lock.d" ] && [ ! -e "$h/abc-11/.lock.d.reclaim" ]'
# Not reclaimed: a live holder of another user (kill -0 says EPERM), and any lock while a .reclaim is left over.
# Both wait out the 10s, so they run side by side.
mkdir -p "$h/abc-13/.lock.d" "$h/abc-14/.lock.d" "$h/abc-14/.lock.d.reclaim"; echo "$dead" >"$h/abc-14/.lock.d/pid"
eperm=; kill -0 1 2>/dev/null || { eperm=1; echo 1 >"$h/abc-13/.lock.d/pid"; PATH="$nf" as s3 handoff write ABC-13 apply >/dev/null 2>"$repo/e13" & }
PATH="$nf" as s3 handoff write ABC-14 apply >/dev/null 2>"$repo/e14" & wait
[ -n "$eperm" ] && check "mkdir lock: another user's live holder is not reclaimed" '[ -e "$h/abc-13/.lock.d" ] && [ -z "$(ls "$h/abc-13"/*.md 2>/dev/null)" ] && grep -q "lock held" "$repo/e13"'
check "mkdir lock: a leftover .reclaim is named when the wait gives up" 'grep -q "abc-14/.lock.d and .*abc-14/.lock.d.reclaim" "$repo/e14"'
rm -rf "$nf"

# Only the front matter says a handoff is consumed: a body line that looks like the field does not
f=$(as s1 handoff write ABC-15 apply); printf 'consumed-by: not really\n' >>"$f"
check "a body consumed-by line does not free the role" '! as s2 handoff write ABC-15 apply 2>/dev/null'
as s1 tidy >/dev/null
check "tidy leaves a handoff whose body says consumed-by" '[ -f "$f" ]'
as s2 handoff read ABC-15 apply >/dev/null
check "consume stamps the front matter, not the body" '[ "$(grep -c "^consumed-by: not really$" "$h/abc-15/archive"/apply-*.md)" = 1 ] && grep -q "^consumed-by: s2 " "$h/abc-15/archive"/apply-*.md'

# A front-matter field reads the same with no space after the colon or with trailing whitespace
mkdir -p "$h/abc-16"
printf -- '---\nticket: abc-16\nrole:apply  \nwritten:   2026-02-03T04:05:06  \nby:s1\nconsumed-by:  \n---\n\ntrimmed\n' >"$h/abc-16/apply-2026-02-03.md"
check "a trimmed role still holds the role for its writer" '! as s2 handoff write ABC-16 apply 2>/dev/null'
as s1 tidy >/dev/null
check "tidy leaves a handoff whose consumed-by holds only whitespace" '[ -f "$h/abc-16/apply-2026-02-03.md" ]'
as s2 handoff read ABC-16 apply >/dev/null
check "trimmed role and written name the archive" '[ -f "$h/abc-16/archive/apply-2026-02-03-040506.md" ]'

# role start rejects an unknown third argument instead of dropping it
e=$("$lc" role start ABC-12 apply --sa x </dev/null 2>&1); rc=$?
check "role start: an unknown third argument is a usage error" '[ "$rc" = 2 ] && [[ $e == *"role start <ticket> <role> [--as <name>]"* ]]'

# handoff write names the ticket's stack ports on one line, from the worktree's .env.local; none, no line (#89)
mkdir -p "$(dirname "$repo")/ABC-20"; printf 'A_PORT=3200\nB_PORT=3201\nOTHER=x\n' >"$(dirname "$repo")/ABC-20/.env.local"
f=$(as s1 handoff write ABC-20 apply)
check "stack ports joined on one line" 'grep -qx "Stack ports: A_PORT=3200 B_PORT=3201" "$f"'
f=$(as s1 handoff write ABC-21 apply)
check "no ports, no Stack ports line" '! grep -q "^Stack ports:" "$f"'

# context lists the last three unconsumed handoffs in name order; with none, no line (#89)
temp_dir cr; cr=$cr/CTX-1; git init -q "$cr" && mkdir "$cr/.orca" && echo '{}' >"$cr/.orca/config.json"
out=$(cd "$cr" && HERDR_PANE_ID=pane-ctx "$lc" context 2>/dev/null)
check "context: no handoffs, no line" '[[ $out != *"unconsumed handoffs"* ]]'
for r in review apply propose orchestrator; do (cd "$cr" && as s1 handoff write CTX-1 "$r" >/dev/null); done
out=$(cd "$cr" && HERDR_PANE_ID=pane-ctx "$lc" context 2>/dev/null)
check "context: unconsumed handoffs line" '[[ $out == *"unconsumed handoffs for ctx-1"* ]]'
got=$(grep '\.md$' <<<"$out" | xargs -n1 basename | cut -d- -f1 | tr '\n' ' ')
check "context: last three in name order" '[ "$got" = "orchestrator propose review " ]'

# consume takes only a direct child of <sharedDir>/handoffs/<ticket>/ with role: front matter (#209)
fmh='---\nticket: abc-30\nrole: apply\nwritten: 2026-01-01T10:00:00\nby: x\nconsumed-by:\n---\n\nbody\n'
mkdir -p "$repo/docs/handoffs"; printf -- "$fmh" >"$repo/docs/handoffs/x.md"
check "consume refuses a file outside <sharedDir>/handoffs" '! e=$("$lc" handoff consume "$repo/docs/handoffs/x.md" 2>&1) && [[ $e == *"is not directly in <sharedDir>/handoffs/<ticket>/"* ]]'
check "refused outside file stays in place, no archive" '[ -f "$repo/docs/handoffs/x.md" ] && [ ! -e "$repo/docs/handoffs/archive" ]'
mkdir -p "$h/abc-30/sub"; printf -- '---\nticket: abc-30\nwritten: 2026-01-01T10:00:00\nconsumed-by:\n---\n' >"$h/abc-30/norole.md"
check "consume refuses a handoff without role:" '! e=$("$lc" handoff consume "$h/abc-30/norole.md" 2>&1) && [[ $e == *"has no role: in its front matter"* ]] && [ -f "$h/abc-30/norole.md" ]'
printf -- "$fmh" >"$h/abc-30/sub/x.md"
check "consume refuses a file deeper than handoffs/<ticket>/" '! e=$("$lc" handoff consume "$h/abc-30/sub/x.md" 2>&1) && [[ $e == *"is not directly in"* ]] && [ -f "$h/abc-30/sub/x.md" ]'
mkdir -p "$repo/docs/archive/handoffs"; printf -- "$fmh" >"$repo/docs/archive/handoffs/guide.md"
check "consume refuses a non-handoff under an archive/ path" '! "$lc" handoff consume "$repo/docs/archive/handoffs/guide.md" 2>/dev/null && [ -f "$repo/docs/archive/handoffs/guide.md" ]'
mkdir -p "$h/abc-30/archive"; printf -- "$fmh" >"$h/abc-30/archive/x.md"
check "consume refuses an already archived handoff" '! "$lc" handoff consume "$h/abc-30/archive/x.md" 2>/dev/null && [ -f "$h/abc-30/archive/x.md" ]'
rm -rf "$h/abc-30"
f=$(as s1 handoff write ABC-31 apply)
check "a written handoff is still consumed" 'as s2 handoff consume "$f" >/dev/null && [ ! -e "$f" ] && [ -n "$(ls "$h/abc-31/archive"/apply-*.md)" ]'

# tidy keeps going past a consumed-by file that consume refuses: the rest are still archived (#209)
mkdir -p "$h/abc-32"
printf -- '---\nticket: abc-32\nwritten: 2026-01-01T10:00:00\nconsumed-by: s1 x\n---\n' >"$h/abc-32/a-norole.md"
for n in b c; do printf -- '---\nticket: abc-32\nrole: apply\nwritten: 2026-01-01T10:00:0%s\nby: x\nconsumed-by: s1 x\n---\n' "${#n}" >"$h/abc-32/$n-apply.md"; done
check "tidy exits 0 past a refused file" 'as s1 tidy >/dev/null 2>&1'
check "tidy archived the consumed handoffs past the refused one" '[ ! -e "$h/abc-32/b-apply.md" ] && [ ! -e "$h/abc-32/c-apply.md" ] && [ "$(ls "$h/abc-32/archive" | wc -l)" = 2 ]'
check "tidy left the refused file in place" '[ -f "$h/abc-32/a-norole.md" ]'
