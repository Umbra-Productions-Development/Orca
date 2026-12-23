## MODIFIED Requirements

### Requirement: Tiered findings file

The review session SHALL write `<gitdir>/orca-findings.md` with a header naming branch, reviewed sha and base, followed, in a code review, by a `Kind: code` line, a `Reviewed: <full sha of HEAD>` line and a `Since:` line; then a passes table with every pass and check and its result or `skipped` and why; in a review that had an earlier code review, a `## Earlier findings` section; then findings grouped as **Blocker**, **Should fix** and **Suggestion**, an empty tier reading `none`. Proposal review SHALL write `Kind: proposal` under its own title.

#### Scenario: Findings file shape
- **WHEN** a review finishes
- **THEN** `orca-findings.md` ends with the three tier sections in that order

#### Scenario: Reviewed sha recorded
- **WHEN** a code review finishes at HEAD `abc…`
- **THEN** the findings file header carries `Kind: code` and `Reviewed: abc…` with the full sha

## ADDED Requirements

### Requirement: Re-review since the recorded sha

Before writing the findings file, a code review SHALL read the earlier one. When its title names the current branch and it holds `Kind: code` and a `Reviewed: <sha>` that is an ancestor of HEAD, the review paths SHALL be the paths `git diff <sha>` changes minus `reviewExcludes`, every pass and check SHALL be given `Since: <sha>`, and the header and the report SHALL cite it. Otherwise the review SHALL run in full against the base. The verifier and gate SHALL still cover the whole diff.

#### Scenario: Scope of a re-review
- **WHEN** the earlier findings file has `Kind: code` and `Reviewed: abc…`, and one commit since `abc…` changes only `src/a.sh`
- **THEN** the review paths are `src/a.sh`, every pass is given `Since: abc…`, the header and the report to the orchestrator read `Since: abc…`, evidence still runs against the base, and the verifier's gate covers the whole tree

#### Scenario: Rebased branch
- **WHEN** the recorded `Reviewed:` sha is not an ancestor of HEAD
- **THEN** the review paths are those since the merge-base with the base, the header reads `Since: none (<sha> not an ancestor of HEAD)`, and every earlier finding still gets a status

#### Scenario: Earlier file is a proposal review
- **WHEN** the findings file holds `Kind: proposal`, or no `Kind:` line
- **THEN** the code review is a first review with `Since: none (first review)` and no `## Earlier findings` section

#### Scenario: Earlier file is another branch's
- **WHEN** the findings file's title names a branch other than the current one, as when stacked branches share one worktree
- **THEN** the code review is a first review with `Since: none (first review)`, and none of that file's findings get a status

### Requirement: Status of earlier findings

In a review that had an earlier code review, each earlier finding SHALL get one status in `## Earlier findings`: `resolved`, `resolved (kept: <reason>)` for a Should fix or Suggestion answered `Keeping it`, `still open`, or `no longer applicable`, each with evidence from the code. A Blocker answered `Keeping it` SHALL be `still open`. Every `still open` finding SHALL be carried into the new tiers at its earlier tier.

#### Scenario: Fixed finding
- **WHEN** an earlier Should fix in `src/a.sh` is fixed by a commit since the recorded sha
- **THEN** `## Earlier findings` lists it as `resolved`, citing what changed

#### Scenario: Finding left unfixed
- **WHEN** an earlier Should fix is still shown by the code
- **THEN** it is `still open` in `## Earlier findings`, it appears under **Should fix**, and the verdict is COMMENT

#### Scenario: Blocker kept
- **WHEN** an earlier Blocker was answered `Keeping it: <reason>` and the code still shows it
- **THEN** it is `still open` and stays a Blocker

### Requirement: Kept answers carry forward

The earlier findings file's `resolved (kept: <reason>)` entries SHALL count as earlier findings, with their recorded reason as their answer. A finding of this round that matches one SHALL be dropped unless it is a Blocker.

#### Scenario: Kept finding raised again
- **WHEN** the earlier findings file lists a Should fix as `resolved (kept: <reason>)`, the code still shows it, and this round's verifier reports the same finding again
- **THEN** `## Earlier findings` lists it as `resolved (kept: <reason>)` again, and the new finding is dropped from this round's tiers
