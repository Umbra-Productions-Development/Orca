## Why

With `stackTool: auto`, `stack_tool` (`bin/orca-lc:655-656`) picks gh-stack when `gh extension list | grep -q 'gh-stack'` matches anywhere in the output. Any extension whose repo or name contains that substring (`someone/gh-stack`, `github/gh-stack-helper`) is then driven with github/gh-stack's CLI contract, and `stack add` dies when `gh stack view` exits with something other than 0 or 2 (issue #200, found in the 2026-11-26 project audit). Reproduced on current main: `printf 'gh stack\tsomeone/gh-stack\tv1\n' | grep -q gh-stack` matches.

## What Changes

- `stack_tool` under `auto` selects gh-stack only when a line of `gh extension list` has a whitespace-delimited field equal to `github/gh-stack`, compared case-insensitively (gh prints the owner/repo as typed at install, so `GitHub/gh-stack` is the same extension); otherwise it selects the git tool.
- `tests/stack.test.sh` gains two cases: a gh stub listing a differently owned `gh-stack` extension (and a `github/gh-stack-…` lookalike) makes `stack add` take the git path; a stub listing `GitHub/gh-stack` makes `stack add` drive gh-stack. The gh-stack stubs write gh's real non-TTY format, tab-separated.
- README's `stackTool` row says `auto` means gh-stack when `github/gh-stack` is installed.

## Impact

- Code: `bin/orca-lc` (`stack_tool`, two lines, and the comment above it). Tests: `tests/stack.test.sh` (two new cases, lookalike and mixed-case owner; needs the test lock). Docs: `README.md` (`stackTool` row).
- Unchanged: an explicit `stackTool: gh-stack` still forces gh-stack whatever is installed; `stackTool: git` unchanged; the existing "gh stack installed" case keeps passing, its stub now tab-separated (`gh stack<TAB>github/gh-stack<TAB>v1.0.0`).
- No command, flag or config key changes; no spec delta (`openspec/specs` does not exist yet, #62).
