## Change

`gh extension list` prints one extension per line, tab-separated when not on a TTY: name, repo, version (real output: `gh stack<TAB>github/gh-stack<TAB>v0.3.0`). The name column itself holds a space (`gh stack`), so the repo is not a fixed awk field. The repo column holds the owner/repo as typed at `gh extension install`, not the canonical name: `gh extension install GitHub/gh-stack` lists `GitHub/gh-stack` (PR #298 review). The match is therefore "some whitespace-delimited field equals `github/gh-stack`, ignoring case":

```
ghx extension list 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if (tolower($i) == "github/gh-stack") f = 1 } END { exit !f }'
```

`tolower` is POSIX awk (gawk, mawk, BSD awk). awk's default field splitting takes tabs and runs of spaces alike, so the match holds for the real tab-separated output. The comment above `stack_tool` names the exact, case-insensitive match.

## Test

Every `GH_STUB` extensions line is written with `printf` and `\t` between columns, the format gh prints off a TTY (PR #298 review), in the lookalike case and in "gh stack installed".

Lookalike case in `tests/stack.test.sh`, after the plain-git cases and before "gh stack installed":

- `GH_STUB` extensions file lists `gh stack\tsomeone/gh-stack\tv1.0.0` and `gh stack-helper\tgithub/gh-stack-helper\tv0.1.0`; config has no `stackTool` (so `auto`).
- `orca-lc stack add two` on `abc-N/one` succeeds, and:
  - `git config branch.abc-N/two.orcaParent` is `abc-N/one` (git tool path);
  - `$GH_STUB/calls` contains no line starting `stack ` (gh-stack never driven).

Mixed-case owner case, right after the lookalike case:

- `GH_STUB` extensions file lists `gh stack\tGitHub/gh-stack\tv0.3.0`; config has no `stackTool` (so `auto`).
- `orca-lc stack add two` on `abc-N/one` succeeds, and:
  - `$GH_STUB/calls` contains a line starting `stack ` (gh-stack driven);
  - `git config branch.abc-N/two.orcaParent` is empty (git tool not used).
- It fails with the case-sensitive match and passes once the match ignores case.

The existing "gh stack installed" case stays the positive case for `github/gh-stack`. Test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`.

## Decisions

- Match a whitespace-delimited field equal to `github/gh-stack`, not a fixed column: the name column contains a space — decided by: user (delegated: recommended option).
- Exact match compared case-insensitively (`tolower($i) == "github/gh-stack"`). This replaces the earlier case-sensitive decision, whose premise ("gh prints the repo's canonical `owner/name`") was false: gh prints the owner/repo as typed at install, so `GitHub/gh-stack` fell back to the git tool, a regression against main's substring match — decided by: user, accepting Excalimbito's should-fix on PR #298 (review comment 4917098559 on `bin/orca-lc`).
- A mixed-case owner (`GitHub/gh-stack`) gets its own test case, asserting gh-stack is driven — decided by: user, accepting the same review comment.
- gh-stack test stubs write tab-separated lines, pinning gh's real non-TTY format — decided by: user, accepting Excalimbito's suggestion on PR #298 (review comment 4917098582 on `tests/stack.test.sh`).
- The mixed-case case is a new case beside the lookalike one, not a rewrite of "gh stack installed", so the lowercase positive case and its gh-stack flow assertions stay as they are — propose.
- Drop the `grep -qE` alternative from the design: task 1.1 already chose awk, and one form keeps the case-insensitive fix to one spot — propose.
- A non-matching gh-stack-like extension falls back to the git tool silently, with no stderr notice; README states what `auto` detects and `stackTool: gh-stack` forces it — decided by: user (delegated: recommended option).
- An explicit `stackTool: gh-stack` is unchanged and still drives whatever `gh stack` resolves to (user's explicit choice) — decided by: user (delegated: recommended option).
- A locally installed gh-stack (`gh extension install .`, no `github/gh-stack` repo column) gets the git tool under `auto`; `stackTool: gh-stack` covers it — decided by: user (delegated: recommended option).
- One negative test case covering both a differently owned repo and a `github/gh-stack-*` lookalike — decided by: user (delegated: recommended option). The positive cases are two: the existing "gh stack installed" case for `github/gh-stack` and the mixed-case owner case for `GitHub/gh-stack` (decision above, review comment 4917098559); restated by propose after the PR #298 local review found the earlier wording ("the existing gh-stack case stays the positive case") contradicted it.
- One change, no spec delta, one PR — propose (no `openspec/specs` baseline until #62).
