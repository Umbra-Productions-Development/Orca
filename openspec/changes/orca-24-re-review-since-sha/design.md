## Context

The findings file is written only by the review session, following the Code review section of `skills/orca/SKILL.md`; `bin/orca-lc` never reads or writes it. Its title today is `# Review — <branch> @ <sha> vs <base>`, and each review, proposal review included, overwrites it. The default passes (`orca-complexity`, `orca-spec`, `orca-standards`) each compute their own review paths as `git diff --name-only "$(git merge-base HEAD <base>)"` minus `reviewExcludes`. So the whole change is to the prose that drives the review session and the passes.

## Findings file header

```
# Review — <branch> @ <short sha> vs <base>
Kind: code
Reviewed: <full sha of HEAD>
Since: <full sha> | none (first review) | none (<sha> not an ancestor of HEAD)
skipDefaultPasses: unknown pass <name>, ignored      (only when there is one)
```

Proposal review writes `Kind: proposal` under its title and otherwise keeps its own form. A file with no `Kind:` line (one written before this change) is treated as not a code review.

## Re-review

At the start of a code review, before anything is written, the review session reads `<gitdir>/orca-findings.md`:

1. No file, or a title naming another branch than the current one (`git branch --show-current`), or `Kind:` is not `code`, or no `Reviewed:` line: a first review. `Since: none (first review)`; everything runs as today.
2. `Reviewed: <sha>` where `git merge-base --is-ancestor <sha> HEAD` succeeds: a re-review. `Since: <sha>`.
3. `Reviewed: <sha>` that is not an ancestor of HEAD (rebase, force-push, unknown object): a full review against the base, `Since: none (<sha> not an ancestor of HEAD)`. Earlier findings still get statuses.

The session keeps the earlier findings in hand, since writing the new file overwrites it. Earlier rounds' still-open findings are already in the earlier file's three tiers; its kept ones are not, so the earlier findings are those tiers plus the `resolved (kept: <reason>)` entries of its `## Earlier findings` section, each with its recorded reason as its answer. The section's other entries are not read.

In a re-review:

- **Review paths** are `git diff --name-only <since>` minus `reviewExcludes`, instead of the paths since the merge-base. The `when` patterns of `reviewPasses` and `reviewChecks` match against these paths.
- **Passes**: each default pass, `reviewPasses` and `reviewChecks` entry gets `Since: <sha>` in addition to the evidence path, the base and the `reviewExcludes` regex. A pass given `Since:` reads `git diff <since>` for its review paths and hunks rather than the diff since the merge-base. The other files a pass reads (the openspec change, the standards file, the evidence) are unchanged. With `Since:`, `orca-spec` reports only what the new hunks contradict and behaviour in them no artifact or criterion asks for, not every requirement or task they leave unmet; `orca-standards` and `orca-complexity` already report only what the hunks introduce.
- **Evidence** still runs as `orca-lc evidence` against the base, for context. Scoping it to the since-range is #303.
- **Verifier and gate** are unchanged: whole diff against the base, whole tree.
- An empty since-diff (no commits since the sha) leaves no review path: each pass reports `skipped: no review path`, and the earlier findings still get statuses. Refusing such a review is #303.

## Earlier findings

After the passes and verifier report and before reconcile, the session gives each earlier finding one status:

- `resolved` — the code no longer shows the claim; cite what changed (a `Fixed in <sha>` answer when there is one).
- `resolved (kept: <reason>)` — a Should fix or Suggestion answered `Keeping it: <reason>`, or an earlier `resolved (kept: <reason>)` entry the code still shows. A Blocker answered `Keeping it` stays `still open`.
- `still open` — the code still shows the claim.
- `no longer applicable` — the code it pointed at is gone or was rewritten so the claim no longer has a subject.

Answers are looked for in the review handoff, the commit bodies in `<since>..HEAD` (in the fallback, where the old sha may be gone, the commits since the merge-base with the base), and the PR's review threads when a PR exists. An answer is a hint; the status is set from the code, and a `Fixed in` the code does not show is `still open`.

Each `still open` finding is carried into this round's findings at its earlier tier, citing `earlier review` as a source, and goes through reconcile with the new findings (a new finding at the same place with the same root cause merges into it). The verdict therefore counts it.

A new finding that matches a `resolved (kept: …)` one (same file, overlapping or adjacent lines, same root cause) is dropped unless it is a Blocker. Without this, the verifier, which reads the whole diff each round, and every pass in the fallback would raise a kept finding again each round.

The section sits between `## Passes` and `## Findings`:

```
## Earlier findings
- `path:line` — <earlier claim> — <earlier tier> — resolved: <evidence>
- `path:line` — <earlier claim> — <earlier tier> — resolved (kept: <reason>)
- `path:line` — <earlier claim> — <earlier tier> — still open: <evidence>
```

`none` when the earlier review had no findings; the section is left out of a first review.

## Report

The review's final report to the orchestrator opens with `Since: <sha>` (or the `none (…)` form) and adds the count of earlier findings per status, as `Earlier findings: <n> resolved, <n> resolved (kept), <n> still open, <n> no longer applicable`.

## Spec delta

The `review-pipeline` capability exists only in the ORCA-3 change (`openspec/changes/orca-3-review-pipeline`), merged in PR #122 but not archived, so `openspec/specs/` has no copy yet. This change's delta MODIFIES its "Tiered findings file" requirement and ADDS "Re-review since the recorded sha", "Status of earlier findings" and "Kept answers carry forward", to be applied after ORCA-3's delta when both are archived.

## Decisions

- Each code review writes a `Reviewed: <full sha>` line under the findings file title; the short sha in the title stays — user (Q1, recommended, accepted).
- The header gets `Kind: code`, proposal review writes `Kind: proposal`; a code re-review starts only from an earlier code review, and proposal rounds stay with #280 — user (Q2, recommended, accepted).
- A re-review's review paths are the paths of `git diff <sha>` minus `reviewExcludes`; every pass gets `Since: <sha>` and that diff; evidence stays against the base and the verifier and gate stay whole-diff, whole-tree — user (Q3, recommended, accepted).
- A recorded sha that is not an ancestor of HEAD falls back to a full review against the base, with `Since: none (<sha> not an ancestor of HEAD)`, and earlier findings still get statuses — user (Q4, recommended, accepted).
- A `## Earlier findings` section gives every earlier finding `resolved`, `still open` or `no longer applicable` with evidence; still-open ones are carried into this round's tiers at their earlier tier — user (Q5, recommended, accepted).
- A Should fix or Suggestion answered `Keeping it` is `resolved (kept: <reason>)`, a Blocker stays `still open`; answers are read from the handoff, commit bodies since the sha and PR threads when a PR exists, and every status is checked against the code — user (Q6, recommended, accepted).
- A findings file whose title names another branch is treated as a first review, since `orca-lc stack add` puts every branch of a stack in one worktree and so one findings file; a per-branch findings file is left as a possible follow-up — PR #335 review (Excalimbito), Should fix.
- Kept answers carry forward: the earlier findings include the earlier file's `resolved (kept: …)` entries, and a new finding matching a kept one is dropped unless it is a Blocker — PR #335 review (Excalimbito), Should fix.
- In the fallback, answers in commit bodies are looked up in the commits since the merge-base with the base, since `<since>..HEAD` has no since sha there — PR #335 review (Excalimbito), Suggestion.
- With `Since:`, `orca-spec` reports only what the new hunks contradict or what no artifact asks for — PR #335 review (Excalimbito), Suggestion.
- The findings header and the report to the orchestrator cite `Since:` — user (confirmed read-back).
- Prose-only change to the skill, the review and default pass agents and `docs/daily-use.md`, with a `review-pipeline` spec delta and no new tests; verified by a manual two-round review on Linux — user (Q7, recommended, accepted).

## Risks

- A since-diff over a merge from the base pulls the base's changes into the review paths; range-diff is #303.
- The status of each earlier finding is a judgement by the review session; requiring evidence from the code for each is the guard.
- A findings file from before this change has no `Kind:` line, so the first review after this lands is a first review.
- Stacked branches share one worktree and so one findings file: moving between them makes each review a first review again, since the file then names the other branch.

## Verification

Task 4.1 was run on Linux from a scratch worktree off this branch, with reviews that followed only this branch's prose:

1. A scratch branch off the change's head; one commit `b8c4555` adding `docs/scratch-note.md` with one sentence written twice.
2. A first review by a fresh agent that read only this branch's `skills/orca/SKILL.md` (Code review, Reconcile), `agents/orca-review.md` and the three default pass agent files, with the installed skill not loaded and the passes done by the agent itself from those files. It wrote `Kind: code`, `Reviewed: b8c4555…`, `Since: none (first review)` and one Suggestion at `docs/scratch-note.md:3`.
3. One fix commit `6b92b3a` removing the repeated sentence.
4. A second review by another fresh agent, the same way. It chose re-review on its own (earlier `Kind: code`, earlier `Reviewed:` sha an ancestor of HEAD by `git merge-base --is-ancestor`), took its review paths and hunks from `git diff b8c4555` (1 path, 1 hunk) and gave the one earlier finding a status.

Evidence, `reviewPasses`, `reviewChecks` and the verifier were skipped in the scratch run; this change leaves them as they were. The scratch branch was removed afterwards.

The second findings file's header and earlier findings:

```
# Review — scratch24/demo @ 6b92b3a vs 5a681d5
Kind: code
Reviewed: 6b92b3a84caf8e747ec505b227f1b46f49ed43d8
Since: b8c4555c40a300bfe21d8c050b8f2f8524b7cee5

## Earlier findings
- `docs/scratch-note.md:3` — the line states the same sentence twice — Suggestion — resolved: line 3 now reads "Run `orca-lc gate` before push." once; changed in 6b92b3a (git diff b8c4555 shows the doubled line replaced by the single sentence)
```

This run supersedes the one the commit checking task 4.1 first described, which used the installed review agents steered by a handoff rather than this branch's prose. That description also miscounted its first round: it had 8 findings, not 9, and the second round gave them 4 resolved, 2 resolved (kept) and 2 still open.

The run predates the PR #335 review rules (the other-branch title check, kept answers carrying forward, the fallback's answer range, orca-spec's narrowed reporting under `Since:`), and its scratch base made the since-only read visible by hunks only, not by paths; those rules were checked by the later local reviews of this branch, not by a scratch run.
