# Design: shellcheck at warning level

## Context

Established facts (main at the time of proposal, shellcheck 0.11.0):

- The gate runs `shellcheck -S error bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh`. Nothing is found at error level.
- `-S warning` over the same files gives 22 findings. Line numbers below are from that run.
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

## Tests

No new tests. The changed paths already run in the suite:

- `role start --replace`: `tests/role-sessions.test.sh` (herdr stub).
- `tokenize`, `_ts` and the command scan: `tests/hook-push.test.sh` and `tests/pretool-*.test.sh`.
- `scan`'s "leak scan failed" message: `tests/leak-check.test.sh`.
- `pnorm`: `tests/install*.test.sh`.

## Decisions

- Raise the gate to `-S warning`, as a second change in #15 that lands before CI — user (recommended, accepted).
- `tests/` is not linted here; it gets a follow-up issue — user (recommended, accepted).
- The threshold stays on the gate's command line instead of in a `.shellcheckrc`, because shellcheck 0.11.0 ignores `severity=` there (tested during propose) — propose, as the mechanism for the user's decision above.
- Rename where an array name and a string name collide across scopes; use a directive with a reason only where a rename cannot help (the literal tilde) — propose, following #89's per-site rule.
- No new tests: existing suites cover every changed path — propose.

## Risks

- A rename in `hooks/pretool.sh` that misses a use changes a block reason or a scan result. Mitigated by the rename being confined to one function or block, and by the hook test suites above.
