## Which calls

Every git call in `bin/orca-lc`, `install.sh`, `hooks/*.sh`, `.githooks/pre-push` and `examples/stack/*.sh` whose output is read was run in a scratch repo under `-c color.ui=always` and `-c color.diff=always` (git 2.56.1), counting lines that carry an escape byte:

| Call | Where | Escapes |
|---|---|---|
| `git show --format= -p …` | `leak_commits` | yes |
| `git diff --stat "$mb"` | `cmd_evidence` | yes |
| `git diff HEAD` | `tree_sig` | yes |
| `git diff --name-only`, `git show --format= --name-only -z` | `cmd_test_affected`, `cmd_evidence`, `leak_commits` | no |
| `git show -s --format=…`, `git log --format=%h`, `git log -1 --format='%H %s'` | `leak_commits`, `cmd_evidence` | no |
| `git log … --format= --raw` | `install.sh` `shipped` | no |
| `git status --porcelain`, `git branch --show-current`, `git config …` | various | never colored |

Only the first three change. The others are left as they are: none of them can print color without a `%C` placeholder in its format, and adding `--no-color` to calls that cannot color would spread the change across unrelated code for nothing.

## Mechanism

`--no-color` on the command line, not `-c color.ui=never`: `color.diff=always` beats `color.ui=never` (the `git show -p` above still printed 8 colored lines with `-c color.ui=never`), while `--no-color` turned every one off under both keys.

## leak_commits

The patch call becomes:

```
git -c core.quotePath=false show --no-color --no-ext-diff --no-textconv --format= -p --no-renames --src-prefix=a/ --dst-prefix=b/ "$c"
```

- `--no-color`: the awk's `^diff --`, `^--- `, `^\+\+\+ `, `^@@` and `^\+` patterns see plain lines again.
- `--no-textconv`: `git show` applies a configured `diff.<driver>.textconv` by default, so the scan read the driver's output, not the committed lines. Leak-check must scan what the push sends.
- `--no-ext-diff`: `git show` does not run `diff.external` unless asked, so this changes nothing today; it is stated so a later `--ext-diff` default or `GIT_EXTERNAL_DIFF` reading can never route the patch through another program. Issue #208 names it.

The `--name-only` and `-s --format` calls in `leak_commits` are left as they are (see Which calls).

## evidence

`git diff --stat "$mb"` becomes `git diff --no-color --stat "$mb"`. The other two git outputs in the evidence file (`--name-only`, `log -1 --format`) are already plain.

## tree_sig

`git diff HEAD` becomes `git diff --no-color --no-ext-diff --no-textconv HEAD`. Under one config the colored signature was deterministic, so no gate run was wrong; but a gate run and a push hook that see different color config (a `GIT_CONFIG_*` variable in one shell, a config edited between them) read the same tree as two. A forced-color user's current marker goes stale once after the upgrade.

`--no-ext-diff`: unlike `git show`, `git diff` runs a configured `diff.external` by default. That program's output replaces git's patch in the hash, so with `diff.external=true` the diff half is empty whatever the tree holds: the gate passes, a tracked edit leaves `gate-fresh` at 0, and a push passes on the old marker (Excalimbito's review comment on PR #286, `bin/orca-lc:84`, with that repro). The gap predates this change; it is closed here because this change edits the same line and adds the same flag to `leak_commits` for #208. A user with `diff.external` set sees a marker go stale on a tracked edit where it did not before, which is the intended behaviour.

`--no-textconv`: `git diff` also applies a configured `diff.<driver>.textconv` by default, so the hash reads the driver's output, not the tree. A driver that maps the old and new contents to the same text (`sh -c "echo same"` for a path with `diff=same` in `.git/info/attributes`) makes `git diff --no-color --no-ext-diff HEAD` print nothing for a tracked edit, and `gate-fresh` stays fresh; with `--no-textconv` the patch comes back (reproduced during the local review of PR #286 by orca-spec and the review session, `bin/orca-lc:84`, and again while amending this proposal). Same class of gap as `diff.external`, predating this change, and the same flag `leak_commits` already passes for the same reason. A user with a textconv driver gets a marker that goes stale once after the upgrade and then tracks the real bytes.

## Tests

Each test sets color through the environment (`GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=<key> GIT_CONFIG_VALUE_0=always`) on the one `orca-lc` call it checks, so the rest of the file's fixture is untouched. Test edits: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`.

`tests/leak-check.test.sh`:

1. **forced color.ui**: a commit adding a denylisted line; `orca-lc leak-check <range>` with `color.ui=always` exits 1 and names the commit and file.
2. **forced color.diff**: the same with `color.diff=always`.
3. **textconv**: a path with a `diff=<driver>` attribute in `.git/info/attributes` and `diff.<driver>.textconv` set to a command that rewrites the denylisted term (`sed s/<term>/xx/`); the commit adding the term to that path is still caught (exit 1, the added line reported). The driver is set through the environment like the color keys.

`tests/base.test.sh`:

4. **evidence under forced color**: `orca-lc evidence` with `color.ui=always`; the evidence file holds no escape byte (`$'\e'`) and its changed-files section still lists `mine.txt`.

`tests/gate-fresh.test.sh`:

5. **forced color does not change the signature**: with a tracked edit in the tree, `orca-lc gate` runs with `color.diff=always`; `orca-lc gate-fresh` without it then reports fresh (0).
6. **diff.external does not hide a tracked edit**: in a new repo, `orca-lc gate` passes with `diff.external=true` (set through `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=diff.external GIT_CONFIG_VALUE_0=true`); a tracked edit to `README` follows; `orca-lc gate-fresh` under the same setting reports stale (1).

7. **textconv does not hide a tracked edit**: in a new repo, `.git/info/attributes` gives every path `diff=same`; `orca-lc gate` passes with `diff.same.textconv` set to `sh -c "echo same"` (through `GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=diff.same.textconv GIT_CONFIG_VALUE_0='sh -c "echo same"'`); a tracked edit to `README` follows; `orca-lc gate-fresh` under the same setting reports stale (1).

Cases 1, 2, 3, 4 and 5 must fail before the fix and pass after; the commit bodies say so. Case 6 is added with the review fixes and must fail without `--no-ext-diff` on `tree_sig` and pass with it; its commit body says so. Case 7 is added after the local review and must fail without `--no-textconv` on `tree_sig` and pass with it; its commit body says so.

## Decisions

- `--no-color` on each affected command rather than `-c color.ui=never`, which `color.diff=always` overrides — user (delegated: recommended option, Q1).
- Only the three calls whose output carries color under forced color change (`leak_commits` patch, evidence `--stat`, `tree_sig` diff); calls that cannot color are left alone — user (delegated: recommended option, Q2).
- `tree_sig` is included, accepting that a forced-color user's marker goes stale once — user (delegated: recommended option, Q3).
- `leak_commits`' patch call also gets `--no-textconv` and `--no-ext-diff`, as issue #208 proposes; the textconv fail-open was reproduced during exploration — user (delegated: recommended option, Q4).
- Tests go into the existing files for each command (`leak-check`, `base`, `gate-fresh`), color set per call through `GIT_CONFIG_*` — user (delegated: recommended option, Q5).
- No static check that greps `bin/orca-lc` for git calls missing `--no-color`; the behaviour tests cover the three calls — user (delegated: recommended option, Q6).
- One change, no spec delta (no `openspec/specs` baseline yet), one PR closing #264 and #208, no docs change — user (delegated: recommended option, Q7).
- `tree_sig`'s `git diff` also gets `--no-ext-diff`, with a `tests/gate-fresh.test.sh` case for `diff.external`, closing the pre-existing gap where a configured external diff hides tracked edits from the gate marker — user, following Excalimbito's review comment on PR #286 (`bin/orca-lc:84`).
- `tree_sig`'s `git diff` also gets `--no-textconv`, with a `tests/gate-fresh.test.sh` case for a textconv driver, closing the pre-existing gap where a driver that maps old and new contents to the same text hides a tracked edit from the gate marker — user, after the local review of PR #286 raised it as a Suggestion (`bin/orca-lc:84`, orca-spec and the review session).

## Risks

- A git older than the `--no-textconv`/`--no-ext-diff` options for `show` and `diff` would refuse the call; both have existed since git 1.7, far below anything else Orca needs.
- A git call added later can reintroduce the leak; the table above and the tests are the guard, not a lint.
