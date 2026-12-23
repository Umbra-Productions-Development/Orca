## 1. Skill

- [x] 1.1 `skills/orca/SKILL.md` Code review: step 1 reads the earlier findings file and decides first review, re-review or fallback (design.md "Re-review"); step 2's review paths come from `git diff --name-only <since>` in a re-review; step 3 gives every pass and check `Since: <sha>`.
- [x] 1.2 Reconcile: give each earlier finding a status, carry still-open ones into the tiers at their earlier tier citing `earlier review` (design.md "Earlier findings").
- [x] 1.3 Findings file template: `Kind:`, `Reviewed:`, `Since:` header lines and the `## Earlier findings` section; state that proposal review writes `Kind: proposal`.
- [x] 1.4 Code review step 1: a findings file whose title names another branch than the current one makes a first review, and its findings are not read (PR #335 review).
- [x] 1.5 Code review step 1 and Reconcile: the earlier findings include the earlier file's `resolved (kept: <reason>)` entries with their reason as the answer, and a new finding matching a kept one is dropped unless it is a Blocker (PR #335 review).
- [x] 1.6 Reconcile: in the fallback, answers in commit bodies are looked up in the commits since the merge-base with the base (PR #335 review).

## 2. Agents

- [x] 2.1 `agents/orca-review.md`: read the earlier findings file before writing, pass `Since:` to each listed agent entry, open the final report with `Since:` and the status counts.
- [x] 2.2 `agents/orca-spec.md`, `agents/orca-standards.md`, `agents/orca-complexity.md`: when given `Since: <sha>`, the review paths and hunks come from `git diff <sha>` instead of the merge-base diff.
- [x] 2.3 `agents/orca-spec.md`: with `Since: <sha>`, report only what the hunks since the sha contradict and behaviour in them no artifact or criterion asks for, not every requirement or task they leave unmet (PR #335 review).

## 3. Docs

- [x] 3.1 `docs/daily-use.md` §4: the recorded sha, the re-review scope, the fallback, and the earlier-findings statuses.

## 4. Verify

- [x] 4.1 On Linux: a code review on a scratch ticket, one fix commit, a second review; the second findings file carries `Since:` the first's `Reviewed:` sha, reads only the since-diff, and gives every earlier finding a status.
