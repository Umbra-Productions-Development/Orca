# Proposal: getting started, config reference, troubleshooting (ORCA-20)

## Why

The README and `docs/daily-use.md` say what Orca is and how one ticket flows, but a new user still pieces together prerequisites, installation and adopting a repository from several places. The config table lives in the README with no types, defaults or examples, and nothing keeps it in step with the keys the code reads. There is no page for the messages a new user hits first.

## What changes

- New `docs/getting-started.md`: prerequisites table, install from `stable`, adopting a repository (`orca-lc init`, and by hand), first ticket.
- New `docs/configuration.md`: every config key with type, default, example and meaning, plus the check-entry format. The README table moves here.
- New `docs/troubleshooting.md`: one entry per common failure, each with the exact message, the cause and the fix.
- New `tests/config-reference.sh`: fails when a key read anywhere is missing from the reference, or the reference names a key nothing reads.
- README: Requirements, Quickstart and Configuration shrink to a line and a link each. `docs/daily-use.md`: per-machine and per-project setup become a link to getting started.

## Dependencies

Stacked on #116 (`orca-16/install-lifecycle`, install tiers and flags) and on #10 (`orca-lc init`). Apply starts once both are below it.

## Out of scope

A docs site. WSL2 and native Windows (Orca is Linux-only for this ticket). `orca-lc init` itself (#10), example stack scripts (#19, linked only), gate-equals-CI docs (#67), `--as` docs (#111), tracker conventions (#124).
