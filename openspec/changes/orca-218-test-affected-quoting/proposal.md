## Why

`orca-lc test-affected` builds one shell string from `testCommand` and the affected file names joined with spaces, then runs it with `bash -c` (`bin/orca-lc`, `cmd_test_affected`). A file name with a space splits into two arguments, and shell metacharacters in a name run as commands (issue #218). The second matters when the diff comes from someone else's branch under review: a file named `x;<command>.test.sh` runs `<command>`. Reproduced on main with a `codegraph` stub that echoes its stdin and `testCommand` set to `printf ARG:%s\\n`: `my file.test.sh` arrives as `ARG:my` and `ARG:file.test.sh`, and `x;echo INJECTED.test.sh` prints `INJECTED.test.sh` from the executed `echo`.

## What Changes

- `cmd_test_affected` reads the affected files into an array, `list`, one per line, and passes them to `bash -c` as positional arguments: `bash -c "$tc \"\$@\"" _ "${list[@]}"`. `testCommand` stays a shell string; each file name reaches it as one argument and is never parsed as shell.
- `cmd_test_affected` reads the diff's names from git NUL-separated (`git diff --name-only -z`, `git ls-files -z`), so a name containing `"` reaches `testCommand` as the real path, not in git's C-quoted form. Names with a tab or non-ASCII take the same path but are unchecked: no test covers them.
- New `tests/test-affected.test.sh` covers a name with a space, a name with `;`, and a name with `"`.

## Impact

- Code: `bin/orca-lc` (`cmd_test_affected`). Tests: new `tests/test-affected.test.sh`.
- Behaviour: none for ordinary file names. No command, flag, config key or output line changes; README, `docs/daily-use.md`, `orca.example.json` and `orca-lc help` are unaffected.
- Out of scope: file names containing `\` (`codegraph affected` 1.6.2 rewrites `\` to `/`, so no change here can deliver them; see design.md Decisions); file names containing a newline (`codegraph affected` emits one name per line, so they cannot be told apart); which files `codegraph affected` picks (#155).
