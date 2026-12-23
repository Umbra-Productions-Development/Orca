## test-affected

`files` is computed from names git reads NUL-separated, then turned back into one per line for `codegraph affected --stdin`:

```bash
{ git diff --name-only -z "$mb"; git ls-files -z --others --exclude-standard; } | tr '\0' '\n' | sort -u | codegraph affected --stdin --quiet
```

Without `-z`, git C-quotes any name holding `"`, `\`, a tab or a byte outside ASCII (`q"uote.test.sh` comes out as `"q\"uote.test.sh"`). The old `bash -c` string happened to undo that quoting; `"$@"` passes it through as is, so the quoted form, not the path, reached `testCommand`. With `-z` git prints the raw bytes. The check at apply against the installed `codegraph` 1.6.2 (not the stub) found that `codegraph affected` passes a `"` name through unchanged but rewrites `\` to `/`, whether the name comes on stdin or as an argument; a test file reached through a source file it covers is not listed at all when its name holds `\`. So `-z` fixes `"` names end to end (tab and non-ASCII names were not checked against `codegraph`), while a `\` name stays broken inside `codegraph`, outside this change (see Decisions).

After `files` is computed and printed as now:

1. Read it into an array with a bash 3.2-safe loop (no `mapfile`, which macOS's bash lacks): `local list=(); while IFS= read -r f; do [ -n "$f" ] && list+=("$f"); done <<<"$files"`.
2. Run `bash -c "$tc \"\$@\"" _ "${list[@]}"`. `_` fills `$0`; the files are `$1…$n`, and `"$@"` inside the string expands each as one word. `testCommand` itself is still parsed by the shell, as today, so `npx vitest run`, `bash tests/run.sh` or a command with its own flags keep working.

The empty-list early return (`no affected test files`) stays before this, so the array is never empty and `"${list[@]}"` never expands an unset array under `set -u` on bash 3.2.

The exit status is still the test command's.

## Tests

New file `tests/test-affected.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). Fixture: `new_repo '{"project":"proj","gate":"true","testCommand":"printf ARG:%s\\\\n"}'`, `$TMPDIR/bin/codegraph` overwritten with a stub that prints its stdin when called as `codegraph affected` (as `tests/base.test.sh` does), a branch `t-1/work`, and two untracked files: `my file.test.sh` and `x;touch pwned.test.sh`.

1. **name with a space**: `orca-lc test-affected` output contains the line `ARG:my file.test.sh` and no line `ARG:my`.
2. **name with `;`**: output contains `ARG:x;touch pwned.test.sh`, and no file `pwned.test.sh` exists in the repo afterwards.

3. **name with `"`**: one more untracked file, `q"uote.test.sh`; output contains `ARG:q"uote.test.sh`, exactly as the name on disk. No `\` name: the real `codegraph` rewrites `\` to `/` (see Decisions), so a `\` case would pass only against the stub.

Cases 1 and 2 fail on main and pass after the fix; case 3 fails before the `-z` change and passes after. The apply commit bodies say so. Case 3 is added to the same file (test-lock on, reason in the commit body, test-lock off).

## Decisions

- File names reach `testCommand` as positional arguments (`bash -c "$tc \"\$@\"" _ …`), not quoted with `printf %q` into the string: no second quoting layer to get right, and it is the issue's proposal and how `tests/run.sh` already hands paths to `bash -c` — decided by: user (delegated: recommended option).
- The array is built with a `while IFS= read -r` loop, one name per line, for bash 3.2; names containing a newline are out of scope, since `codegraph affected` emits one name per line — decided by: user (delegated: recommended option).
- The printed list of affected files stays as it is — decided by: user (delegated: recommended option).
- The test is a new file, `tests/test-affected.test.sh`, rather than a case in `tests/base.test.sh`, which is about base selection — decided by: user (delegated: recommended option).
- No doc change: README's "Test runner `test-affected` calls with the affected files" and `docs/daily-use.md` stay accurate — decided by: user (delegated: recommended option).
- One change, no spec delta, one PR — decided by: user (delegated: recommended option).
- Names are read from git NUL-separated (`git diff --name-only -z`, `git ls-files -z`) and turned back into newlines with `tr '\0' '\n'` before `sort -u | codegraph affected --stdin`, so names with `"`, `\`, a tab or non-ASCII reach `testCommand` raw instead of C-quoted; checked against the real `codegraph`, with a test case for `"` and `\` (narrowed by the next Decision: `\` out of scope, test case for `"` only) — decided by: user (PR #293 review, should-fix comment on `bin/orca-lc:395`, https://github.com/Umbra-Productions-Development/Orca/pull/293#discussion_r4917542173).
- Names holding `\` are out of scope: `codegraph affected` 1.6.2 rewrites `\` to `/` on stdin and in arguments, and drops a `\` test file reached through its source file, so no change to `cmd_test_affected` can deliver such a name. The `-z` read stays, test case 3 covers the `"` name only, and the `codegraph` behaviour goes to the orchestrator as an upstream follow-up — decided by: user (after the apply check on the PR #293 review thread, https://github.com/Umbra-Productions-Development/Orca/pull/293#discussion_r4917542173).

## Risks

- A `testCommand` that itself refers to `$@`, `$1` or `$*` now sees the file names, where before those expanded empty. No shipped default or example does this.
