## 1. Command

- [x] 1.1 `bin/orca-lc`: `cmd_review` dispatching `publish`, usage (exit 2) otherwise; `review` in the main `case` and `USAGE` line `review publish <ticket> [--yes]`. `review-queue` unchanged (design.md "Command").
- [x] 1.2 Worktree lookup from the ticket (design.md "Steps" 1).
- [x] 1.3 Findings parse: header, passes table, three tiers, `—` locations; die on a missing or unparseable file (Steps 2).
- [x] 1.4 PR lookup, fresh-sha check, own-PR check, already-published check, all through `ghx` (Steps 3–6).
- [x] 1.5 Placement from `git diff -U0 <merge-base>..<sha>` hunks (design.md "Placement").
- [x] 1.6 Review body, comment bodies and event (design.md "Review content"); preview output (design.md "Preview"); `--yes` posts the payload with one `ghx api --method POST … --input`, prints `html_url`, reports gh's error on failure.

## 2. Tests

- [x] 2.1 `tests/stub/gh`: `pr list` fields, `api user`, reviews GET/POST, `post-fails` (design.md "Tests"; test edit under `orca-lc test-lock on`, reason in the commit body).
- [x] 2.2 New `tests/review-publish.test.sh` with cases 1–12 of design.md "Tests", the round-2 cases it lists (every tier `none`, evidence holding ` — `, a local `main` behind `origin/main`) and the round-4 cases 13–15 (test edit, same rule).

## 3. Docs

- [x] 3.1 `skills/orca/SKILL.md`: "Posting a review" names `orca-lc review publish <ticket>`, preview first, `--yes` only after the user approves in the turn, and its refusals (stale, own PR, already published); the review role's Owns line points at it.
- [x] 3.2 `agents/orca-review.md`: posting goes through `orca-lc review publish`, preview only unless the orchestrator relays the user's approval in the turn.
- [x] 3.3 `README.md`: a features bullet for `review publish`; `docs/daily-use.md` Review step names the command.

## 4. Verify

- [x] 4.1 Run the gate; it must pass.
- [ ] 4.2 Verified on Linux: a preview against a real open PR of another author (no `--yes`), the output recorded in the PR body.
