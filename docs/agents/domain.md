# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Before exploring, read these

- **`GLOSSARY.md`** at the repo root.
- **`openspec/changes/<change>/design.md`** and `openspec/changes/archive/*/design.md`: the `## Decisions` section of each change that touches the area you're about to work in.

If any of these files don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `/domain-modeling` skill creates `GLOSSARY.md` when a term actually gets resolved.

## Decisions

This repo has no `docs/adr/`. When a skill says to read or write an ADR, use the `## Decisions` section of the change's `design.md`, one line per decision with who decided. If no change is open for it, record the decision as a comment on the issue, or ask the user where it goes when there is no issue. Don't create `docs/adr/`.

If your output contradicts a recorded decision, surface it explicitly rather than silently overriding:

> _Contradicts the decision on X in `openspec/changes/<change>/design.md`, but worth reopening because…_

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).
