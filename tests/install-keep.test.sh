# install.sh replaces only what Orca installed: a third-party skill of the same name is kept, a stale copy of
# Orca's own (a directory with subdirectories too) is refreshed. Run: tests/run.sh tests/install-keep.test.sh
# lib.sh's sandbox: HOME is $TMPDIR/home, install.sh runs only from $ORCA_SRC or a clone under $TMPDIR.
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
src="$ORCA_SRC"; tmp="$TMPDIR"; unset CLAUDE_CONFIG_DIR XDG_STATE_HOME
# install.sh requires claude gh herdr and asks `claude plugin list`; stubs in lib.sh's $TMPDIR/bin (first on PATH)
# shadow the real ones, so a runner without them still passes and the real claude is never called.
for t in claude gh herdr; do printf '#!/bin/sh\nexit 0\n' > "$TMPDIR/bin/$t"; chmod +x "$TMPDIR/bin/$t"; done
sk="$HOME/.claude/skills"

ok() { [ "$1" = 0 ] || fail "$2"; }
run() { out=$(bash "$src/install.sh" "$@" </dev/null 2>&1); st=$?; }
# ln -s copies in Git Bash without Developer Mode; the link cases need real links.
mkdir "$tmp/probe-src"; ln -s "$tmp/probe-src" "$tmp/probe" 2>/dev/null; [ -L "$tmp/probe" ] && links=1 || links=0

run; ok $st "fresh install exits 0"
cmp -s "$sk/grilling/SKILL.md" "$src/skills/grilling/SKILL.md"; ok $? "fresh install puts Orca's grilling in place"
run; ok $st "second run exits 0"
case "$out" in *kept*) ok 1 "second run keeps nothing";; *) ok 0 "second run keeps nothing";; esac

rm -rf "$sk/grilling"; mkdir -p "$sk/grilling"; printf -- '---\nname: grilling\n---\nthird party\n' > "$sk/grilling/SKILL.md"
run; ok $st "install with a third-party grilling dir exits 0"
grep -qx 'third party' "$sk/grilling/SKILL.md"; ok $? "third-party grilling dir left untouched"
case "$out" in *"kept $sk/grilling"*) ok 0 "kept grilling is reported";; *) ok 1 "kept grilling is reported: $out";; esac
run --force; grep -qx 'third party' "$sk/grilling/SKILL.md"; ok $? "--force leaves the third-party grilling too"

rm -rf "$sk/orca"; mkdir -p "$sk/orca"; git -C "$src" show 6468a79:skills/orca/SKILL.md > "$sk/orca/SKILL.md"
run; ok $st "install over a stale copy of Orca's skill exits 0"
cmp -s "$sk/orca/SKILL.md" "$src/skills/orca/SKILL.md"; ok $? "stale copy of Orca's skill refreshed"

ag="$HOME/.claude/agents/orca-verifier.md"; rm -f "$ag"; echo 'third-party agent' > "$ag"
run --force; ok $st "install with a third-party agent exits 0"
grep -qx 'third-party agent' "$ag"; ok $? "third-party agent left untouched, even with --force"
case "$out" in *"kept $ag"*) ok 0 "kept agent is reported";; *) ok 1 "kept agent is reported: $out";; esac
rm -f "$ag"; run

if [ "$links" = 1 ]; then
  rm -rf "$sk/grilling"; mkdir -p "$tmp/elsewhere/grilling"; echo 'linked third party' > "$tmp/elsewhere/grilling/SKILL.md"
  ln -s "$tmp/elsewhere/grilling" "$sk/grilling"
  run; ok $st "install with a third-party grilling link exits 0, not refused"
  [ "$(readlink "$sk/grilling")" = "$tmp/elsewhere/grilling" ]; ok $? "third-party grilling link left in place"

  other="$tmp/other-orca"; mkdir -p "$other/bin" "$other/skills/orca"; touch "$other/bin/orca-lc"
  rm -rf "$sk/orca"; ln -s "$other/skills/orca" "$sk/orca"
  run; [ "$st" = 1 ]; ok $? "a link into another Orca checkout still refuses without --force"
  run --force; [ "$(readlink "$sk/orca")" = "$src/skills/orca" ]; ok $? "--force moves it to this checkout"

  rm -rf "$sk/grilling"; ln -s "$tmp/nonexistent/grilling" "$sk/grilling"
  run; ok $st "install over a dangling third-party grilling link exits 0"
  [ "$(readlink "$sk/grilling")" = "$src/skills/grilling" ]; ok $? "a dangling link is replaced by Orca's"

  # A relative link spelled from the link's own directory: up to / from $sk, then down the physical path.
  up=$(cd "$sk" && pwd -P | sed 's|[^/][^/]*|..|g'); up=${up#/}
  rel="$up$(cd "$src" && pwd -P)/skills/orca"; rm -rf "$sk/orca"; ln -s "$rel" "$sk/orca"
  run; ok $st "install over a relative link into this checkout exits 0"
  case "$out" in *"kept $sk/orca"*) ok 1 "a relative link into this checkout is not kept: $out";;
    *) ok 0 "a relative link into this checkout is not kept";; esac
  [ "$(readlink "$sk/orca")" = "$rel" ]; ok $? "a relative link into this checkout is left as it is"

  other_p=$(cd "$other" && pwd -P); rel="$up$other_p/skills/orca"; rm -rf "$sk/orca"; ln -s "$rel" "$sk/orca"
  run; [ "$st" = 1 ]; ok $? "a relative link into another Orca checkout still refuses without --force"
  case "$out" in *"belongs to the Orca checkout at $other_p, not this one"*) ok 0 "the refusal names the other checkout's physical path";;
    *) ok 1 "the refusal names the other checkout's physical path: $out";; esac
  [ "$(readlink "$sk/orca")" = "$rel" ]; ok $? "the refused run leaves the relative link as it is"
  run --force; [ "$(readlink "$sk/orca")" = "$src/skills/orca" ]; ok $? "--force moves the relative link to this checkout"

  # A relative link under a symlinked config dir: ~/.claude -> phys/dot. The kernel takes ../.. from the physical
  # phys/dot/skills to phys, where co links to this checkout; read as text, ../.. from ~/.claude/skills is $HOME,
  # where a decoy Orca checkout sits. Only the physical reading finds this checkout.
  mkdir -p "$tmp/phys" "$HOME/co/bin" "$HOME/co/skills/orca"; touch "$HOME/co/bin/orca-lc"
  mv "$HOME/.claude" "$tmp/phys/dot"; ln -s "$tmp/phys/dot" "$HOME/.claude"; ln -s "$src" "$tmp/phys/co"
  rel=../../co/skills/orca; rm -rf "$sk/orca"; ln -s "$rel" "$sk/orca"
  run; ok $st "install over a relative link under a symlinked config dir exits 0: $out"
  case "$out" in *"kept $sk/orca"*) ok 1 "a relative link under a symlinked config dir is not kept: $out";;
    *) ok 0 "a relative link under a symlinked config dir is not kept";; esac
  [ "$(readlink "$sk/orca")" = "$rel" ]; ok $? "a relative link under a symlinked config dir is left as it is"

  # A rerun through another spelling of this checkout: the manifest's checkout is compared physically, so neither
  # order turns a current link into another checkout's.
  ln -s "$src" "$tmp/alias"; rm -rf "$sk/orca"
  out=$(bash "$tmp/alias/install.sh" </dev/null 2>&1); st=$?; ok $st "install through an alias of this checkout exits 0: $out"
  was=$(readlink "$sk/orca")
  run; ok $st "a rerun through this checkout's own spelling exits 0: $out"
  case "$out" in *"belongs to the Orca checkout"*) ok 1 "a rerun through another spelling names no other checkout: $out";;
    *) ok 0 "a rerun through another spelling names no other checkout";; esac
  [ "$(readlink "$sk/orca")" = "$was" ]; ok $? "a rerun through another spelling leaves the link as it is"
  out=$(bash "$tmp/alias/install.sh" </dev/null 2>&1); st=$?; ok $st "a rerun through the alias again exits 0: $out"
  case "$out" in *"belongs to the Orca checkout"*) ok 1 "the alias rerun names no other checkout: $out";;
    *) ok 0 "the alias rerun names no other checkout";; esac
  [ "$(readlink "$sk/orca")" = "$was" ]; ok $? "the alias rerun leaves the link as it is"

  # Link text with a trailing slash, as tab completion writes it.
  up=$(cd "$sk" && pwd -P | sed 's|[^/][^/]*|..|g'); up=${up#/}
  rel="$up$(cd "$src" && pwd -P)/skills/orca/"; rm -rf "$sk/orca"; ln -s "$rel" "$sk/orca"
  run; ok $st "install over a relative link with a trailing slash exits 0: $out"
  case "$out" in *"kept $sk/orca"*) ok 1 "a relative link with a trailing slash is not kept: $out";;
    *) ok 0 "a relative link with a trailing slash is not kept";; esac
  [ "$(readlink "$sk/orca")" = "$rel" ]; ok $? "a relative link with a trailing slash is left as it is"

  # Uninstall removes a relative link into this checkout and leaves the checkout's skill alone.
  rel="$up$(cd "$src" && pwd -P)/skills/orca"; rm -rf "$sk/orca"; ln -s "$rel" "$sk/orca"
  run; ok $st "install over a relative link before uninstall exits 0: $out"
  run --uninstall; ok $st "uninstall exits 0: $out"
  [ ! -e "$sk/orca" ] && [ ! -L "$sk/orca" ]; ok $? "uninstall removes a relative link into this checkout"
  [ -f "$src/skills/orca/SKILL.md" ]; ok $? "uninstall leaves this checkout's skills/orca intact"
else
  echo "  SKIP: ln -s copies here (no native symlinks); link cases skipped"
fi

# A copy directory with a subdirectory: no shipped skill has one yet, so commit one in a scratch clone.
repo="$tmp/repo"; git clone -q "$src" "$repo"; cp "$src/install.sh" "$repo/install.sh"
mkdir -p "$repo/skills/nested/ref"; echo top > "$repo/skills/nested/SKILL.md"; echo ref > "$repo/skills/nested/ref/notes.md"
git -C "$repo" add -A; git -C "$repo" -c user.name=t -c user.email=t@t commit -qm nested
export HOME="$tmp/home2"; mkdir -p "$HOME/.claude/skills"; sk="$HOME/.claude/skills"
cp -R "$repo/skills/nested" "$sk/nested"; echo '# older' > "$sk/nested/ref/notes.md"
echo '# older' > "$repo/skills/nested/ref/notes.md"; git -C "$repo" -c user.name=t -c user.email=t@t commit -qam older
echo ref > "$repo/skills/nested/ref/notes.md"; git -C "$repo" -c user.name=t -c user.email=t@t commit -qam current
run2() { out=$(bash "$repo/install.sh" "$@" </dev/null 2>&1); st=$?; }
run2; ok $st "install over a copy directory with a subdirectory exits 0"
cmp -s "$sk/nested/ref/notes.md" "$repo/skills/nested/ref/notes.md"; ok $? "copy with a subdirectory recognised as Orca's and refreshed"
rm -rf "$sk/nested"; cp -R "$repo/skills/nested" "$sk/nested"; rm -f "$sk/nested/ref/notes.md"; echo mine > "$sk/nested/ref/mine.md"
run2 --force; [ -f "$sk/nested/ref/mine.md" ]; ok $? "a subdirectory holding a foreign file keeps the whole directory"
