## Why

#15 puts the gate in CI. A comment on #15 (follow-ups from #89) asks to also raise the shellcheck threshold from `-S error` to `-S warning`. At `-S error` the gate passes today, but shellcheck 0.11.0 reports 22 warnings in the files it checks: 7 in `bin/orca-lc`, 14 in `hooks/pretool.sh` and 1 in `install.sh`. The 7 in `bin/orca-lc` showed up after #89 left that file at zero findings, so without a check at warning level they come back.

## What Changes

- Each of the 22 warnings is fixed with a rewrite that behaves the same. Most are a name used as an array in one scope and as a string in another, fixed by renaming one of them. The literal `"~"` patterns get an inline directive with a one-line reason. Per-site detail is in design.md.
- The gate's checks move out of the `gate` string in `.orca/config.json` into a tracked script, `scripts/gate.sh`. `.orca` is gitignored and every worktree links the same shared directory, so a change to the string cannot ship in a branch and changes every worktree's gate at once; a tracked script ships with its branch, and CI can run it (`orca-15-ci-checks`).
- In that script the shellcheck call goes from `-S error` to `-S warning`. The file list is the old one plus `scripts/*.sh`, so the script lints itself.
- The shared config's `gate` becomes a call to the script, with a fallback to the old string on branches that don't have it yet. That edit is an environment step for the orchestrator, not part of the diff (design.md, Transition).
- `tests/` is still not linted. That is a follow-up.

## Impact

- Code: `bin/orca-lc`, `hooks/pretool.sh` and `install.sh`. No command, flag, output or config key changes.
- New: `scripts/gate.sh`, the same checks as today's gate string, at `-S warning`.
- Environment: the shared `.orca/config.json` `gate`, edited by the orchestrator (design.md, Transition).
- Tests: no new tests. Every site is a local rename, a quoting change or a directive, and the existing suites that run those paths cover it (design.md, Tests).
- Lands before `orca-15-ci-checks`, in the same pull request, so CI starts at warning level.

## Done when

- `shellcheck -S warning bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh scripts/*.sh` prints nothing and exits 0.
- `bash scripts/gate.sh` passes from the worktree root, and `orca-lc gate` passes once the shared config calls the script.
