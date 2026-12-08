## 1. Skill

- [x] 1.1 `skills/orca/SKILL.md` Code review: before step 1, read the earlier findings file and decide first review, re-review or fallback (design.md "Re-review"); step 1's review paths come from `git diff --name-only <since>` in a re-review; step 2 gives every pass and check `Since: <sha>`.
- [x] 1.2 Reconcile: give each earlier finding a status, carry still-open ones into the tiers at their earlier tier citing `earlier review` (design.md "Earlier findings").
- [x] 1.3 Findings file template: `Kind:`, `Reviewed:`, `Since:` header lines and the `## Earlier findings` section; state that proposal review writes `Kind: proposal`.

## 2. Agents

- [x] 2.1 `agents/orca-review.md`: read the earlier findings file before writing, pass `Since:` to each listed agent entry, open the final report with `Since:` and the status counts.
- [x] 2.2 `agents/orca-spec.md`, `agents/orca-standards.md`, `agents/orca-complexity.md`: when given `Since: <sha>`, the review paths and hunks come from `git diff <sha>` instead of the merge-base diff.

## 3. Docs

- [ ] 3.1 `docs/daily-use.md` §4: the recorded sha, the re-review scope, the fallback, and the earlier-findings statuses.

## 4. Verify

- [ ] 4.1 On Linux: a code review on a scratch ticket, one fix commit, a second review; the second findings file carries `Since:` the first's `Reviewed:` sha, reads only the since-diff, and gives every earlier finding a status.
