## Change

`gh extension list` prints one extension per line, tab-separated when not on a TTY: name, repo, version (real output: `gh stack<TAB>github/gh-stack<TAB>v0.3.0`). The name column itself holds a space (`gh stack`), so the repo is not a fixed awk field. The match is therefore "some whitespace-delimited field equals `github/gh-stack`":

```
ghx extension list 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i == "github/gh-stack") f = 1 } END { exit !f }'
```

(An equivalent `grep -qE '(^|[[:space:]])github/gh-stack([[:space:]]|$)'` is acceptable; apply picks one.) This holds for the real tab-separated output and for the test stub's space-separated line. The comment above `stack_tool` names the exact match.

## Test

New case in `tests/stack.test.sh`, after the plain-git cases and before "gh stack installed":

- `GH_STUB` extensions file lists `gh stack  someone/gh-stack  v1.0.0` and `gh stack-helper  github/gh-stack-helper  v0.1.0`; config has no `stackTool` (so `auto`).
- `orca-lc stack add two` on `abc-N/one` succeeds, and:
  - `git config branch.abc-N/two.orcaParent` is `abc-N/one` (git tool path);
  - `$GH_STUB/calls` contains no line starting `stack ` (gh-stack never driven).

The existing "gh stack installed" case is the positive case for `github/gh-stack`. Test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`.

## Decisions

- Match a whitespace-delimited field equal to `github/gh-stack`, not a fixed column: the name column contains a space — decided by: user (delegated: recommended option).
- Case-sensitive exact match; gh prints the repo's canonical `owner/name` — decided by: user (delegated: recommended option).
- A non-matching gh-stack-like extension falls back to the git tool silently, with no stderr notice; README states what `auto` detects and `stackTool: gh-stack` forces it — decided by: user (delegated: recommended option).
- An explicit `stackTool: gh-stack` is unchanged and still drives whatever `gh stack` resolves to (user's explicit choice) — decided by: user (delegated: recommended option).
- A locally installed gh-stack (`gh extension install .`, no `github/gh-stack` repo column) gets the git tool under `auto`; `stackTool: gh-stack` covers it — decided by: user (delegated: recommended option).
- One new test case covering both a differently owned repo and a `github/gh-stack-*` lookalike; the existing gh-stack case stays the positive case — decided by: user (delegated: recommended option).
- One change, no spec delta, one PR — propose (no `openspec/specs` baseline until #62).
