# Tasks

- [x] 1. `docs/configuration.md`: table of every top-level key of `orca.example.json` (type, default, example, one-line what), the sections for `claude.mcp`, `leakCheck`, `reviewExcludes`, `skipDefaultPasses` and `testGlob`, and the check-entry section; move the README table here. Take each default from the code (or write "none"), not from the README; note where `init` writes something else.
- [x] 2. `tests/config-reference.test.sh` (test lock on, reason in the commit body): reference = example top-level keys, every `cfg`/hook-read key in the reference; passes against task 1.
- [x] 3. `docs/getting-started.md`: prerequisites table matching the README tiers, install with `git clone -b stable`, adopt with `orca-lc init` and by hand (example values are samples), `herdr integration install claude`, first ticket with apply and review as orchestrator subagents.
- [x] 4. `docs/troubleshooting.md`: the twelve entries in design.md, each with the message as the code prints it.
- [x] 5. README: Requirements, Quickstart and Configuration become a line and a link; Install clone line takes `-b stable`. daily-use.md setup sections become a link, two-checkout layout under "If you also develop Orca", key reference points at configuration.md.
- [x] 6. Check every link and every quoted message against the code; no WSL2 content.
- [x] 7. `orca-lc gate` passes.
- [ ] 8. Review: follow getting-started literally in a throwaway HOME and sample repo on native Linux (install, adopt, `worktree up`, `role start propose`); record each step and any deviation.
