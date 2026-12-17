## Context

`cmd_evidence` (`bin/orca-lc`) takes an explicit base as given (label `given`), computes `mb=$(git merge-base HEAD "$base")` before writing, and uses `$mb` for all three sections. Before #149 only the two git sections used the merge base; `detect_changes` got the ref name, which is where #88's leak most likely came from. Checked during exploration with the current `codebase-memory-mcp`: `detect_changes --base-branch origin/main` and `--base-branch <merge-base sha>` both report only the branch's file, while `--base-branch main` (stale) adds the upstream one.

## Test

Case 15 in `tests/base.test.sh`, after case 14, using the existing `stale_repo` fixture and the file's existing stubs (`codebase-memory-mcp` echoes its arguments, `codegraph affected` echoes its stdin):

```
# 15. evidence, explicit remote base, stale local main: only <base>..HEAD in every section (#88)
r=$(stale_repo); om=$(git -C "$r" rev-parse origin/main)
out=$(evidence "$r" origin/main)
```

Assertions:

1. `Base: origin/main (given)`;
2. `Merge base: $om`;
3. `--base-branch $om` (the blast-radius section gets the merge-base sha);
4. `mine.txt` appears;
5. `upstream.txt` appears nowhere in the file (affected tests and changed files, through the stubs and `--stat`).

The fixture leaves local `main` at the seed, so the case fails whenever any section measures against local `main`. It passes on main today; the commit body says so and why (fixed by #149), instead of the usual fails-before/passes-after note.

## Decisions

- Test-only change: add the missing #88 test and close #88 against #149, no code change and no hardening for ambiguous refs — user (Q1, recommended, accepted).
- The test is a new case 15 in `tests/base.test.sh`, not an extension of case 3, which covers the opposite scenario (a given stale base honoured) — user (Q2, recommended, accepted).
- Case 15 asserts the `Base:` line, the `Merge base:` sha, `detect_changes` getting that sha, `mine.txt` present and `upstream.txt` absent — user (Q3, recommended, accepted).
- One openspec change with no spec delta (no `openspec/specs` baseline yet, #62), one PR; the commit body states the test passes as-is — user (Q4, recommended, accepted).
- Case 15 keeps its own fixture line and assertions instead of sharing case 1's (PR #329 review comment 4917075987, suggestion): every case in `tests/base.test.sh` is written out in full, one scenario each, and a helper for two cases would save four lines at the cost of hiding which base and label each case checks — propose (user delegated the call through the orchestrator).

## Risks

- A test that never failed proves less than one that did. It still pins the behaviour #88 asks for against regressions in `cmd_evidence`'s base handling.
