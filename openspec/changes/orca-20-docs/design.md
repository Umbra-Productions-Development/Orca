# Design: getting started, config reference, troubleshooting

## Context

- `orca.example.json` has 34 top-level keys. `tests/init.test.sh` pins that `orca-lc init --yes` writes exactly those keys in that order (`init_defaults` in `bin/orca-lc`), so the example is the complete key set.
- Keys are read three ways: `cfg '.<key>' [default]` in `bin/orca-lc`; direct `jq` on the config in `bin/orca-lc` (`roles`, `claude.mcp`), `cfg ".$3"` in `stack_run`/`stack_check` (`stackUp`, `stackDown`, `migrateCommand`), and `hooks/pretool.sh` (`testGlob`, `sourceGlob`, `leakCheck`, `toolAdvice`); and in prose by the skills and agents (`reviewPasses`, `applyChecks`, `reviewChecks`, `reviewExcludes`, `skipDefaultPasses`, `standardsFile`, `prShareLimit`, `tracker`).
- Code defaults when a key is absent: `baseBranch` main, `ticketPattern` `[A-Z]+-[0-9]+`, `sharedDir` `<main checkout>/.orca`, `gateTimeoutMin` 30, `portScheme` 3000/100/10, `stackTool` auto, `discoveriesDir` discoveries, `handoffArchiveDays` 7, `minFreeMemMb` 3000, `roleStartTimeoutMs` 60000, `toolAdvice` true. `init` writes its own proposals (`prShareLimit` 1500, `reviewPasses` `["security-review"]`); the reference states the absent-key default and notes what `init` writes where they differ.
- README already carries #116's tiers (required: Claude Code 2.1.318+, git, bash, jq, gh, herdr; recommended: codegraph, codebase-memory-mcp, direnv, openspec, mattpocock-skills fallback; optional: flock, playwright-mcp), install flags, update and uninstall. Its clone line has no `-b stable`; `stable` exists on origin.
- `orca-lc init [--yes]` is on main (#10): proposes `project`, `baseBranch`, `ticketPattern`, `tracker`, `testCommand`, `gate`, `stackUp`, `stackDown`, `ports`; Enter accepts, typed input replaces, `-` empties; shows the config and asks `Write <file>? [y/N]`; adds `.orca` to `.gitignore`; rerun edits; refuses without a terminal unless `--yes`.
- Apply and review run by default as `orca-apply` / `orca-review` subagents the orchestrator dispatches (#103); `orca-lc role start <ticket> apply|review` drives one by hand.
- Example stack scripts are in `examples/stack/` (#19).

## docs/getting-started.md

1. Prerequisites: table Tool | Tier | Enables | Install link, tiers exactly as the README's Requirements, then `herdr integration install claude`, which `role start` needs for the session id. Only Linux is verified so far.
2. Install: `git clone -b stable https://github.com/Umbra-Productions-Development/Orca.git && cd Orca && ./install.sh`; links to README Install for flags, update and uninstall.
3. Adopt a repository: `orca-lc init` as implemented (the prompts above, `--yes`, rerun to edit). By hand, in a few lines: copy `orca.example.json` to `.orca/config.json`, replace its sample values (they are samples, not defaults), set `gate`, `ticketPattern`, `baseBranch` and `sharedDir`, add a `.orca` line to `.gitignore`. Links to configuration.md and to `examples/stack/` for `stackUp`/`stackDown`.
4. First ticket: the short sequence (herdr tab `orchestrator` in the main checkout, `orca-lc worktree up <ticket>`, `orca-lc role start <ticket> propose`, the orchestrator dispatches apply and review as subagents, push behind the gate, `worktree down`), linking to daily-use.md for the walkthrough.

## docs/configuration.md

- One table: Key | Type | Default | Example | What, one row per top-level key of `orca.example.json` (34); `stackUp` and `stackDown` get a row each; `claude` is written `claude.mcp`, `portScheme` as `portScheme`. "What" is one line.
- Below it, a short section each for the keys that need more: `claude.mcp`, `leakCheck`, `reviewExcludes`, `skipDefaultPasses`, `testGlob`.
- Section "Check entries": skill name, agent name, `{"do": ...}`, optional `"when": "<regex>"`.
- Links to `orca.example.json` as the full example.

## docs/troubleshooting.md

Twelve entries, each: message as printed, cause, fix:

1. Gate marker stale (`gate=stale`; push blocked "git push blocked: gate marker missing or stale for <t>. …").
2. Gate timed out (`ORCA_GATE_TIMEOUT`, exit 124; raise `gateTimeoutMin`, or `0` for no limit).
3. A hook did not fire (install not run, config dir mismatch, `.orca/config.json` missing at the repo root).
4. A session blocked at startup ("orca-lc: <name> is waiting at a prompt in tab '<tab>' (pane <p>): … Answer it there, then rerun this command.").
5. herdr has not reported a session id ("herdr has not reported a session id for <name> yet; …"; `herdr integration install claude`, or rerun).
6. `role start` refuses on memory ("only <n> MB of memory available, under minFreeMemMb <min>. …"; retire an idle session or lower `minFreeMemMb`).
7. Ports clash (`portScheme` modulo collision between two tickets: edit one worktree's `.env.local`, or a larger `slots`; neighbours overlap when `ports` outnumbers `step`: raise `step`).
8. `gh` uses the wrong account (direnv `.envrc` token not loaded; `direnv exec <repo> gh …`).
9. `git merge` blocked.
10. Test file edit blocked.
11. Install stops: the install belongs to another checkout ("… belongs to the Orca checkout at <path>, not this one"; `--force`).
12. Install stops: the install is in another config dir ("installed into <dir>, not <dir>; run ./install.sh --uninstall with CLAUDE_CONFIG_DIR=<dir> first").

## Moves

- README: Requirements → one line naming the required tools + link to getting-started; Quickstart → link; Configuration table → link to configuration.md. Install stays as #116 left it, except the clone line takes `-b stable`.
- daily-use.md: "Setup, once per machine" and "once per project" → link to getting-started; the two-checkout `Orca-stable` layout stays under "If you also develop Orca"; "Every key is in the README" → configuration.md.

## Test

`tests/config-reference.test.sh`, picked up by `tests/run.sh` through its `*.test.sh` glob:

- Reference set: first-column backticked keys of the table in `docs/configuration.md`, reduced to their top level (`claude.mcp` → `claude`, `stackUp / stackDown` → both).
- Example set: top-level keys of `orca.example.json`.
- Read set: keys from `cfg '.<key>` in `bin/orca-lc` and `.<key>` config lookups in `hooks/*.sh`, reduced to their top level.
- Fails, naming the key, when reference ≠ example, or when a read key is not in the reference. No hand-kept list of skill-read keys: the example covers them, and `init.test.sh` keeps the example equal to what `init` writes.

## Decisions

- No stacking: #116, #10, #18 and #19 are on main; getting-started documents `init` as implemented — user (round 2, supersedes Q1, Q3, Q9 of round 1).
- getting-started owns the prerequisites table; README links; install mechanics stay in README — user (Q2, recommended, accepted).
- Config reference in `docs/configuration.md`, one table plus a check-entry section; README table moves there — user (Q4, recommended, accepted).
- A test keeps the reference and the keys the code reads in step — user (Q5, recommended, accepted).
- First ticket short and linked to daily-use; daily-use setup becomes a link; two-checkout layout stays in daily-use; README Quickstart becomes a link — user (Q7, recommended, accepted).
- First ticket shows apply and review as subagents the orchestrator dispatches; `role start` is the by-hand way — user (round 2, confirmed).
- Review verifies the "never seen Orca" criterion by following getting-started literally in a throwaway HOME and sample repo — user (Q8, recommended, accepted).
- No WSL2 content; verification on native Linux only — user (scope change relayed by the orchestrator).
- Test is `tests/config-reference.test.sh`: reference = example top-level keys, every `cfg`/hook-read key in the reference, no hand-kept skill list — user (round 2 Q1, recommended, accepted).
- getting-started clones with `-b stable`; the README clone line changes to match — user (round 2 Q2, recommended, accepted).
- Troubleshooting has eleven entries: the nine of round 1 plus gate timeout and the `minFreeMemMb` refusal; messages quoted from current main — user (round 2 Q3, recommended, accepted).
- Prerequisites add `herdr integration install claude`, and troubleshooting a twelfth entry for `herdr has not reported a session id`: `role start` reads the session id herdr learns from that integration's hook — Excalimbito's review of PR #283 (should fix), confirmed against `session_id` in `bin/orca-lc` and herdr 0.9.5.
- The ports-clash fix names `.env.local` and `slots` only, since `step` and `base` leave two tickets in the same slot; `step` is the fix for neighbours overlapping — Excalimbito's review of PR #283 (should fix), checked against `ports_for` in `bin/orca-lc`.
- By-hand adoption stays, in a few lines, warning that the example holds samples, not defaults — user (round 2 Q4, recommended, accepted).
- Config table has a one-line "What"; `claude.mcp`, `leakCheck`, `reviewExcludes`, `skipDefaultPasses` and `testGlob` get a short section below it — user (round 2 Q5, recommended, accepted).

## Risks

- A later change to a quoted message leaves troubleshooting wrong; task 6 checks each quote against the code, and no test pins them.
