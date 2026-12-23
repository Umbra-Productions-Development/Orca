## Why

After the author pushes fixes or rebases, the next code review re-reads the whole branch against the base and cannot say which earlier findings are resolved (issue #24). The findings file, `<gitdir>/orca-findings.md`, is overwritten by each review; its title carries a short sha, but nothing reads it back, nothing scopes the next round to what changed, and nothing gives earlier findings a status. Every round therefore finds new points in code earlier rounds already passed, and the orchestrator cannot tell a fixed finding from a forgotten one.

## What Changes

- Every code review records the HEAD it reviewed as a `Reviewed: <full sha>` line, and a `Kind: code` line, under the findings file's title. Proposal review writes `Kind: proposal`.
- A code review that finds an earlier code review's findings file for the current branch reads it before overwriting it and becomes a re-review: its review paths are the paths changed since the recorded sha, every pass gets `Since: <sha>` and that diff, and the header and the report to the orchestrator cite `Since: <sha>`.
- When the recorded sha is not an ancestor of HEAD (rebase, force-push), the re-review falls back to a full review against the base and says so in its `Since:` line.
- A findings file whose title names another branch (stacked branches share one worktree) makes the code review a first review, and its findings are not read.
- A new `## Earlier findings` section gives every earlier finding a status: `resolved`, `still open` or `no longer applicable`, with the evidence for it. Still-open findings are carried into this round's tiers at their earlier tier, so the verdict counts them. A `Keeping it` answer resolves a Should fix or Suggestion as `resolved (kept: <reason>)`, never a Blocker.
- Kept answers carry forward: the earlier file's `resolved (kept: <reason>)` entries count as earlier findings with their recorded reason, and a new finding matching one is dropped unless it is a Blocker.
- The three default pass agents honour `Since:`; with it, `orca-spec` reports only what the new hunks contradict and behaviour in them no artifact asks for. Evidence, the verifier and the gate are unchanged.

## Capabilities

### Modified Capabilities

- `review-pipeline`: the tiered findings file gains the `Reviewed:`, `Kind:` and `Since:` header lines and the `## Earlier findings` section; three new requirements define the re-review: Re-review since the recorded sha, Status of earlier findings, and Kept answers carry forward.

## Impact

- Prose only: `skills/orca/SKILL.md` (Code review, the findings file template), `agents/orca-review.md`, `agents/orca-spec.md`, `agents/orca-standards.md`, `agents/orca-complexity.md`, `docs/daily-use.md` §4. No change to `bin/orca-lc`, hooks, config keys or tests.
- Out of scope, owned by #303 (v0.4): evidence scoped to the since-range and its blast radius, `Since:` in review handoffs, `Scope: full`, refusing a review at an unchanged sha, range-diff after a rebase, and the sha in the posted review body (with #23). Limits on what a re-review may raise and round caps: #225. Proposal-review rounds: #280.
