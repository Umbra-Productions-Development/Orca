## Why

A user whose git config forces color (`color.ui=always` or `color.diff=always`) gets ANSI escape codes in git output even when it is piped. Three `bin/orca-lc` calls read or keep that output as text:

- `leak_commits` parses `git show -p` with awk. Under forced color no line matches `^diff --git` or `^\+`, no added line is scanned, and `orca-lc leak-check` (range mode, `--pre-push`, the gate's leak step) passes a commit it should refuse (issue #208). Reproduced on current main with git 2.56.1: a denylisted term is caught (rc=1) with no color config and missed (rc=0) under each of `color.ui=always` and `color.diff=always`.
- `cmd_evidence` writes `git diff --stat` into the evidence file, which the review passes and `orca-verifier` read as text; under forced color the section carries escape codes (issue #264). Reproduced the same way.
- `tree_sig` hashes `git diff HEAD` into the gate marker, so the same tree signs differently with and without forced color. With `diff.external` set, `git diff` runs that program in place of its own diff, so the signature cannot see tracked edits: `gate-fresh` stays fresh after an edit and a push passes on the old marker (shown in Excalimbito's review comment on PR #286; the gap predates this change). A configured textconv driver does the same: `git diff` hashes the driver's output, so a driver that maps old and new contents to the same text hides the edit (raised by the local review of PR #286; also predates this change).

The `git show -p` in `leak_commits` also applies a configured textconv driver: with `diff.<driver>.textconv` set for a path, the scan reads the driver's output instead of the committed lines, and a driver that rewrites a denylisted term lets it through (reproduced: rc=0). Issue #208's proposal already names `--no-textconv` and `--no-ext-diff` for these calls.

`-c color.ui=never` is not a fix: `color.diff=always` overrides it (checked with git 2.56.1: 8 colored lines remain). The `--no-color` option on the command is what turns color off whatever the config says.

## What Changes

- `leak_commits`: the `git show -p` call gets `--no-color --no-ext-diff --no-textconv`, so the scan reads the committed bytes as plain text.
- `cmd_evidence`: `git diff --stat` gets `--no-color`.
- `tree_sig`: `git diff HEAD` gets `--no-color --no-ext-diff --no-textconv`, so a forced-color config does not change the tree's signature and neither a configured `diff.external` nor a textconv driver can hide a tracked edit from it.
- Tests: forced-color cases in `tests/leak-check.test.sh` (both config keys), `tests/base.test.sh` (evidence) and `tests/gate-fresh.test.sh` (gate marker); a textconv case in `tests/leak-check.test.sh`; `diff.external` and textconv cases in `tests/gate-fresh.test.sh`.

## Impact

- Code: `bin/orca-lc` (`leak_commits`, `cmd_evidence`, `tree_sig`). Tests: `tests/leak-check.test.sh`, `tests/base.test.sh`, `tests/gate-fresh.test.sh`.
- Behaviour: leak-check now refuses denylisted commits for users with forced color or a textconv driver, where it passed them before. Evidence files are plain text. A user with `diff.external` or a textconv driver set gets a stale marker after a tracked edit, where the gate stayed fresh before; a user with a textconv driver also sees the current marker go stale once after the upgrade. A forced-color user's existing gate marker goes stale once after the upgrade, since `tree_sig` no longer hashes the color codes.
- No command, flag or config key changes; README, `orca.example.json`, `orca-lc help` and docs are unaffected.
- Out of scope: git calls whose output cannot carry color under forced color (`--name-only`, `--format` without `%C`, `--porcelain`, `branch --show-current`, `config`), checked one by one during exploration.
- Closes #264 and #208 in one PR.
