# Tasks

Apply starts only when #116 and #10 are below this branch.

- [ ] 1. `docs/configuration.md`: table of every key (type, default, example, what) and the check-entry section; move the README table here. Take each default from the code (or write "none"), not from the README (proposal review, suggestion 4).
- [ ] 2. `tests/config-reference.sh` (test lock on, reason in the commit body), wired into `tests/run.sh`; passes against task 1; read set from code and skills, example checked as a subset of the reference.
- [ ] 3. `docs/getting-started.md`: prerequisites table matching the README tiers, install from `stable`, adopt with `orca-lc init` and by hand, first ticket.
- [ ] 4. `docs/troubleshooting.md`: the nine entries in design.md, each with the message as the code prints it.
- [ ] 5. README: Requirements, Quickstart and Configuration become a line and a link; daily-use.md setup sections become a link, two-checkout layout under "If you also develop Orca", key reference points at configuration.md.
- [ ] 6. Check every link and every quoted message against the code; no WSL2 content.
- [ ] 7. `orca-lc gate` passes.
- [ ] 8. Review: follow getting-started literally in a throwaway HOME and sample repo on native Linux (install, adopt, `worktree up`, `role start propose`); record each step and any deviation.
