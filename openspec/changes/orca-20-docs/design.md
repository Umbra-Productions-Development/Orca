# Design: getting started, config reference, troubleshooting

## Context

- The README's 25 config keys match the keys read by `bin/orca-lc` (`cfg '.key' [default]`), `hooks/pretool.sh` (`testGlob`, `sourceGlob`) and the skills (`reviewPasses`, `applyChecks`, `reviewChecks`, `prShareLimit`, `tracker`). Defaults in code: `baseBranch` main, `ticketPattern` `[A-Z]+-[0-9]+`, `sharedDir` `<main checkout>/.orca`, `portScheme` 3000/100/10, `stackTool` auto, `discoveriesDir` discoveries, `handoffArchiveDays` 7.
- #116 rewrites README Requirements into required / recommended / optional tiers and adds install flags, update and uninstall.
- `orca-lc init` does not exist yet; #10 states its interface.
- `role start` today dies with "<name> is blocked at a prompt; answer it in tab '<tab>', then rerun this command"; #18 will change that.
- Block messages come from `hooks/pretool.sh` (push without fresh marker, `git merge`, test file edit) and `install.sh` (another checkout, another config dir).

## docs/getting-started.md

1. Prerequisites: table Tool | Tier | Enables | Install link, tiers exactly as #116's README (required: Claude Code, git, bash, jq, gh, herdr; recommended: codegraph, codebase-memory-mcp, direnv, openspec, mattpocock-skills fallback; optional: flock). Linux only.
2. Install: `git clone -b stable https://github.com/Umbra-Productions-Development/Orca.git && cd Orca && ./install.sh`; links to README Install for flags, update and uninstall.
3. Adopt a repository: `orca-lc init` as #10 describes it (proposed values, Enter accepts, typed input replaces, `-` empties, final confirmation, `--yes`, rerun to edit); then by hand: copy `orca.example.json`, edit the minimum keys (`gate`, `ticketPattern`, `baseBranch`, `sharedDir`), add `.orca/` to `.gitignore`. Links to configuration.md and to #19's example stack scripts for `stackUp`/`stackDown`.
4. First ticket: the short command sequence (herdr tab `orchestrator` in the main checkout, `orca-lc worktree up <ticket>`, `orca-lc role start <ticket> propose`, then apply, review, push behind the gate, `worktree down`), linking to daily-use.md for the walkthrough.

## docs/configuration.md

- One table: Key | Type | Default | Example | What. One row per key, the 25 above; `stackUp` and `stackDown` get a row each.
- Section "Check entries": skill name, agent name, `{"do": ...}`, optional `"when": "<regex>"`.
- Links to `orca.example.json` as the full example.

## docs/troubleshooting.md

Nine entries, each: message as printed, cause, fix (proposal review, suggestion 3):

1. Gate marker stale (`gate=stale`, push blocked "gate marker missing or stale"); the push block is this entry.
2. A hook did not fire (install not run, config dir mismatch, `.orca/config.json` missing at the repo root).
3. A session blocked at startup (`role start` message above; answer in the tab, rerun).
4. Ports clash (`portScheme` modulo collision between two tickets; change `slots`/`step` or `base`).
5. `gh` uses the wrong account (direnv `.envrc` token not loaded; `direnv exec <repo> gh …`).
6. `git merge` blocked.
7. Test file edit blocked.
8. Install stops: the install belongs to another checkout.
9. Install stops: the install is in another config dir.

## Moves

- README: Requirements → one line naming the required tools + link to getting-started; Quickstart → link; Configuration table → link to configuration.md. Install section stays as #116 left it.
- daily-use.md: "Setup, once per machine" and "once per project" → link to getting-started; the two-checkout `Orca-stable` layout stays under "If you also develop Orca"; "Every key is in the README" → configuration.md.

## Test

`tests/config-reference.sh`, standalone and run by `tests/run.sh`:

- Read set, from code and skills only: keys from `cfg '\.<key>` in `bin/orca-lc`, `.<key>` lookups on the config in `hooks/*.sh`, and the skill-read keys (`reviewPasses`, `applyChecks`, `reviewChecks`, `prShareLimit`, `tracker`), nested keys reduced to their top level. The skill list is maintained by hand in the test: the skills read keys in prose, with no pattern to grep; a new skill-read key is added there in the same change (proposal review, suggestion 2).
- Reference set: first-column backticked keys of the table in `docs/configuration.md`.
- Example set: top-level keys of `orca.example.json`.
- Fails, naming the key, when read ≠ reference, or when the example has a key not in the reference (proposal review, should-fix 1).

## Decisions

- Stack this change on #116's branch and on #10; apply waits for both — user (Q1, Q9).
- getting-started owns the prerequisites table; README links; install mechanics stay in README — user (Q2, recommended, accepted).
- Document `orca-lc init` ahead of #10, by-hand steps beside it; #10 updates the section if its implementation differs (noted on #10) — user (Q3, Q9).
- Config reference in `docs/configuration.md`, one table plus a check-entry section; README table moves there — user (Q4, recommended, accepted).
- New `tests/config-reference.sh` keeps every read key in the reference and vice versa — user (Q5, recommended, accepted).
- Troubleshooting: the ticket's five entries plus push, merge, test-edit and install blocks — user (Q6, recommended, accepted).
- First ticket short and linked to daily-use; daily-use setup becomes a link; two-checkout layout stays in daily-use; README Quickstart becomes a link — user (Q7, recommended, accepted).
- Review verifies the "never seen Orca" criterion by following getting-started literally in a throwaway HOME and sample repo — user (Q8, recommended, accepted).
- No WSL2 content; verification on native Linux only — user (scope change relayed by the orchestrator).

## Risks

- If #10's `init` differs from the documented interface, the docs are wrong until #10 updates them; the comment on #10 records that duty.
- #18 changes the blocked-startup behaviour; its entry here must follow (follow-up sent to the orchestrator).
