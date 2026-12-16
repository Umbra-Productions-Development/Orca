## Why

`.github/workflows/secrets.yml` checks the gitleaks binary against a SHA-256, but takes `actions/checkout` by its moving `v4` tag (line 18). A tag can be moved to other code, so the action is the weaker of the two (issue #170, from the 2026-11-26 project audit). #15 will add more workflows; nothing stops them using tags too.

## What Changes

- `secrets.yml` uses `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0`, the commit `v4` and `v4.4.0` point to today. No other change to the workflow.
- New `tests/workflows.test.sh`: each `uses:` in `.github/workflows/*.yml` and `*.yaml` must name a 40-hex commit SHA followed by a `# vX.Y.Z` comment naming the exact release (`# v4.4.0`, not `# v4`). Local actions (`./…`) and `docker://` references are exempt. The gate runs it through `tests/run.sh`, so #15's workflows are held to the rule. It is a line scan, not a YAML parser: it catches unpinned refs as workflows are written, not YAML written to evade it, which review covers (design.md "Known limits").

## Impact

- Files: `.github/workflows/secrets.yml`, new `tests/workflows.test.sh`.
- Behaviour: the secrets workflow runs the same checkout code it runs today; a later `v4` release no longer reaches it until someone bumps the pin. No command, flag or config key changes; README, `orca.example.json` and `orca-lc help` are unaffected.
- Out of scope: moving to a newer checkout major, and automatic pin bumps (Dependabot); both go to the orchestrator as follow-ups.
