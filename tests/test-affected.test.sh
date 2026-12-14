# test-affected hands each affected file to testCommand as one argument, never parsed as shell (#218)
# fixture: testCommand prints each argument on its own line; codegraph affected echoes its stdin, so the
# affected files are the branch's untracked files.
printf '#!/bin/sh\n[ "$1" = affected ] && cat\nexit 0\n' > "$TMPDIR/bin/codegraph"
r=$(new_repo '{"project":"proj","gate":"true","testCommand":"printf ARG:%s\\\\n"}')
git -C "$r" checkout -q -b t-1/work
: > "$r/my file.test.sh"; : > "$r/x;touch pwned.test.sh"
: > "$r/q\"uote.test.sh"; : > "$r/back\\slash.test.sh"
out=$(cd "$r" && orca-lc test-affected 2>&1)

# 1. name with a space: one argument, not split
grep -qxF "ARG:my file.test.sh" <<<"$out" || fail "space: 'ARG:my file.test.sh' line missing: $out"
if grep -qxF "ARG:my" <<<"$out"; then fail "space: name split into 'ARG:my': $out"; fi

# 2. name with ';': one argument, nothing after the ';' runs
grep -qxF "ARG:x;touch pwned.test.sh" <<<"$out" || fail "semicolon: 'ARG:x;touch pwned.test.sh' line missing: $out"
[ ! -e "$r/pwned.test.sh" ] || fail "semicolon: file name ran as shell, pwned.test.sh created"

# 3. names with '"' and '\': the name on disk, not git's C-quoted form
grep -qxF 'ARG:q"uote.test.sh' <<<"$out" || fail "quote: 'ARG:q\"uote.test.sh' line missing: $out"
grep -qxF 'ARG:back\slash.test.sh' <<<"$out" || fail "backslash: 'ARG:back\\slash.test.sh' line missing: $out"
