## Why

Review writes its tiered findings to `<gitdir>/orca-findings.md` (#3), and the skill's "Posting a review" section describes how they should reach the PR, but nothing does the posting: a session builds the `gh api` call by hand each time (issue #23). Hand-built posts fail in known ways. GitHub rejects the whole review when one inline comment points at a line outside the diff. It refuses APPROVE on the author's own PR. And nothing stops a review made at an older sha, or the same review posted twice.

## What Changes

- New command `orca-lc review publish <ticket> [--yes]`. It reads the ticket worktree's findings file, finds the ticket branch's open PR, and builds one GitHub review: the body with the reviewed sha, base and verdict, the passes table, and the findings that cannot be inline; one inline comment per finding that can, opening with its tier.
- Without `--yes` it only prints the preview: the event, the body, and where each finding lands. `--yes` posts it in one API call. The skill says to pass `--yes` only after the user approves in the current turn.
- It refuses, with or without `--yes`, when: no single worktree or no open PR matches the ticket; the findings sha is not the PR's head sha; the gh user authored the PR; or the gh user has already posted a review at that sha.
- The skill's "Posting a review" section, the `orca-review` agent and `docs/daily-use.md` name the command; `USAGE` and README list it.
- New `tests/review-publish.test.sh`; `tests/stub/gh` learns the calls the command makes.

## Capabilities

### New Capabilities

- `review-publish`: posting the findings file to the ticket's PR as one GitHub review.

### Modified Capabilities

None.

## Impact

- Code: `bin/orca-lc` (`cmd_review`, with `publish` its only subcommand; `review-queue` is untouched), `USAGE`.
- Tests: new `tests/review-publish.test.sh`; `tests/stub/gh` extended (both test edits).
- Docs: `skills/orca/SKILL.md` ("Posting a review", review role), `agents/orca-review.md`, `README.md`, `docs/daily-use.md` (Review step).
- No config key changes; `orca.example.json` is unaffected.
- Out of scope: re-review and answering threads (#4); role authority, allow rules, outbox and action log (#311, which extends this command).
