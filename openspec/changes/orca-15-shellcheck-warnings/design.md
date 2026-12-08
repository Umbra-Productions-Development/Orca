# Design: shellcheck at warning level

## Context

Established facts (main at the time of proposal, shellcheck 0.11.0):

- The gate runs `shellcheck -S error bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh`. Nothing is found at error level.
- `-S warning` over the same files gives 22 findings. Line numbers below are from that run.
- The gate string lives in `.orca/config.json`, which is gitignored and shared by every worktree (see The gate script).
- shellcheck does not track scope. A name used as an array in one function and as a string in another gives SC2178 and SC2128, even though bash keeps the two apart.
- A `severity=` line in `.shellcheckrc` is not honoured by shellcheck 0.11.0: tested with `severity=warning`, style findings were still reported. The threshold therefore stays on the gate's command line, and no `.shellcheckrc` is added. Nothing needs a project-wide exclude.

## Per-site changes

General rule: if a name is used as an array in one scope and as a string in another, rename it in one of them, covering every function that reads it through dynamic scope. Use a directive with a reason only where a rename cannot help. Directives go on the line directly above the flagged command, never above a `case` branch (#89 proposal review, should-fix 1: that is a parse error).

| Site | Finding | Change | Why it behaves the same |
|---|---|---|---|
| `bin/orca-lc:910,958-962` (`role start`) | SC2178, SC2128 on `old` | Rename `role start`'s string `old` to `old_ag` (the declaration at `:910` and every use in that block) | `old` is a separate array local in `handoff write` (`:470`); the rename stays inside one function |
| `bin/orca-lc:981,1021` | SC1010 on `--until done` | Quote it: `--until "done"` | Same argument to herdr; the quotes only stop the keyword parse |
| `hooks/pretool.sh:189,224,324,326` (`tokenize`, `_ts`) | SC2178, SC2128 on `hd` | Rename `mask`'s array `hd` to `mhd`: its `local` at `:66` and every use in `mask` and the helpers that read it through dynamic scope (`:85`, `:116`, `:118`, `:127`). `tokenize`'s string `hd` stays | `mask` declares `hd` `local`; only `mask` and the helpers it calls see it, and the rename covers all of them |
| `hooks/pretool.sh:583-584` (commit advice, top level) | SC2178, SC2128 on `r` | Rename this `r` to `crole` | `tokenize`'s array `r` is a `local`, so the two never meet; `crole` is used nowhere else |
| `hooks/pretool.sh:679,684-685` (`scan`) | SC2178, SC2128 on `r` | Rename `scan`'s `local r` to `why` | `scan` declares it `local`; the rename stays inside `scan`; `why` is not a variable anywhere else in the hook |
| `hooks/pretool.sh:52,625` | SC2088 | Directive `# shellcheck disable=SC2088`, reason: `"~"` is matched literally on purpose; `$HOME` is what it is replaced with | No code change |
| `hooks/pretool.sh:239` | SC1083 on `[\({]` | Write the bracket as `[\(\{]` | The same character class |
| `hooks/pretool.sh:605` | SC2209 on `ta_mk=write` | `ta_mk='write'` (and `'search'` on the same line) | Same string |
| `install.sh:241` (`pnorm`) | SC1007 on `tail=` | `tail=''` | Same empty value |

If a site turns out not to fit its row (for example, the "rename" target really is shared through dynamic scope), apply uses the directive with a reason and notes it in the commit body.

## The gate script

Why the gate leaves `.orca/config.json` (found during apply, ORCA-15 apply's report to the orchestrator):

- `.gitignore` lists `.orca`, and in each worktree `.orca` is a link to one shared directory. A change to the `gate` string is not in any branch's diff, and it changes the gate of every worktree the moment it is saved.
- A fresh CI checkout has no `.orca/config.json`, so CI cannot read the gate from it.

`scripts/gate.sh`, tracked, run as `bash scripts/gate.sh` (no reliance on the executable bit, which Git Bash on Windows may not keep):

```bash
#!/usr/bin/env bash
# The project gate. orca-lc gate runs it through the gate key in .orca/config.json; CI runs it directly.
set -e
shopt -s nullglob
cd "$(git rev-parse --show-toplevel)"
files=(bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh scripts/*.sh)
for f in "${files[@]}"; do bash -n "$f"; done
jq empty orca.example.json
if command -v shellcheck >/dev/null; then shellcheck -S warning "${files[@]}"; else echo "gate: shellcheck not installed, skipped"; fi
if [ -x tests/run.sh ]; then tests/run.sh; fi
if command -v gitleaks >/dev/null; then gitleaks git --redact --no-banner .; else echo "gate: gitleaks not installed, skipped"; fi
```

- The steps, their order and their messages are today's gate string, with two changes: `-S warning`, and `scripts/*.sh` in the file list.
- One array feeds both `bash -n` and shellcheck, so the two lists cannot drift apart.
- The script reads nothing from `.orca/config.json`. It needs only bash, git, jq and the optional linters. `orca-lc gate` keeps reading the `gate` key, as it does for any project; only this repository's value changes.

## Transition

Every worktree runs the one shared `gate` string against its own branch, and branches other than this one have no `scripts/gate.sh` until they are rebased on a `main` that has it. The string therefore runs the script when the checkout has it, and the old command otherwise.

Environment step for the orchestrator, not an apply task: set the shared `.orca/config.json` `gate` to the line below. Make it before apply runs task 2.2. It can be made at any time, since a branch without the script still runs the old command unchanged.

```
if [ -f scripts/gate.sh ]; then exec bash scripts/gate.sh; fi; shopt -s nullglob; set -e; for f in bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh; do bash -n "$f"; done; jq empty orca.example.json; if command -v shellcheck >/dev/null; then shellcheck -S error bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh; else echo "gate: shellcheck not installed, skipped"; fi; if [ -x tests/run.sh ]; then tests/run.sh; fi; if command -v gitleaks >/dev/null; then gitleaks git --redact --no-banner .; else echo "gate: gitleaks not installed, skipped"; fi
```

That is the current string, unchanged, behind one `if … exec` prefix. `orca-lc gate` runs the string with `bash -c` from the worktree root, so `exec` hands that shell to the script, and the script's exit status is the gate's.

Removing the fallback is a follow-up for the orchestrator: once this pull request is merged and no open branch lacks `scripts/gate.sh`, the string becomes `bash scripts/gate.sh`.

## Tests

No new tests. The changed paths already run in the suite:

- `role start --replace`: `tests/role-sessions.test.sh` (herdr stub).
- `tokenize`, `_ts` and the command scan: `tests/hook-push.test.sh` and `tests/pretool-*.test.sh`.
- `scan`'s "leak scan failed" message: `tests/leak-check.test.sh`.
- `pnorm`: `tests/install*.test.sh`.

`scripts/gate.sh` gets no test file: it is the gate, run by every `orca-lc gate` and, after `orca-15-ci-checks`, by CI. Task 2.2 runs it both directly and through `orca-lc gate`.

## Decisions

- Raise the gate to `-S warning`, as a second change in #15 that lands before CI — user (recommended, accepted).
- `tests/` is not linted here; it gets a follow-up issue — user (recommended, accepted).
- The threshold stays on the gate's command line instead of in a `.shellcheckrc`, because shellcheck 0.11.0 ignores `severity=` there (tested during propose) — propose, as the mechanism for the user's decision above.
- Rename where an array name and a string name collide across scopes; use a directive with a reason only where a rename cannot help (the literal tilde) — propose, following #89's per-site rule.
- No new tests: existing suites cover every changed path — propose.
- The gate's checks move into a tracked script, `scripts/gate.sh`; the shared config's `gate` becomes a call to it, so each worktree runs its own branch's version, and CI calls the same script — user (2026-12-08, via the orchestrator, after apply found `.orca` gitignored and shared).
- The script lives in this change, which lands first, so `-S warning` ships in the script from the start — propose.
- The shared config's string runs the script when present and the old command otherwise, until every open branch has the script; the orchestrator makes that edit and later removes the fallback — propose, from the user's decision above.
- The script reads nothing from `.orca/config.json`, and lints itself (`scripts/*.sh` in its file list) — propose.

## Risks

- A rename in `hooks/pretool.sh` that misses a use changes a block reason or a scan result. Mitigated by the rename being confined to one function or block, and by the hook test suites above.
- A slip in the shared string's fallback breaks the gate of every worktree at once. Mitigated by the fallback being today's string unchanged behind one prefix; the orchestrator runs `orca-lc gate --force` in one worktree without the script after the edit.
