## Change

`cmd_context` in `bin/orca-lc`:

```
local u; u=$(( $(cmd_triage | wc -l) )); [ "$u" -gt 0 ] && echo "discoveries awaiting enforcement: $u (orca-lc triage)"
```

Arithmetic expansion drops the leading blanks BSD `wc -l` writes and keeps GNU's output as is; it needs no extra process (`tr`) and keeps `wc` (`grep -c ''` would exit 1 on an empty triage and need `|| true` under the script's error handling).

## Test

New case at the end of `tests/discover.test.sh`, which already leaves two live discoveries awaiting enforcement (`loose.md` untagged; `some-rule.md` is archived by then, so check the count the file state gives at that point and create discoveries as needed to make it known):

- A stub directory holds an executable `wc` that runs the real `wc` and reprints its number as `printf '%8d\n'`, the BSD shape.
- One call, `PATH="<stubdir>:$PATH" orca-lc context`, and its output contains the exact line `discoveries awaiting enforcement: N (orca-lc triage)` with N the live count, and does not match `enforcement: +[0-9]` with more than one space.
- The stub is scoped to that one call; the rest of the file keeps the normal PATH.

This is a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`. The case must fail before the code change and pass after it.

## Verification

The issue's "Verified on macOS" box cannot be ticked from Linux. The stub test reproduces the BSD padding on Linux; the PR notes say so and leave the macOS box for a run on a Mac.

## Decisions

- Trim with arithmetic expansion `$(( ... ))`, keeping `wc -l` — decided by: user (delegated: recommended option).
- Scope is the one `wc -l` in `cmd_context`; it is the only `wc` in the shipped code, so no other count is in scope — decided by: user (delegated: recommended option).
- Add a regression case to `tests/discover.test.sh` with a padding `wc` stub on PATH for one call, under the test lock — decided by: user (delegated: recommended option).
- macOS verification stays an open PR checkbox; Linux evidence is the stub test — decided by: user (delegated: recommended option).
- One change, no spec delta, one PR — decided by: user (delegated: recommended option); no `openspec/specs` baseline until #62, as in orca-128-install-closing-line.
