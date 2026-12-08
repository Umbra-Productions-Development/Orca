## MODIFIED Requirements

### Requirement: Tiered findings file

The review session SHALL write `<gitdir>/orca-findings.md` with a header naming branch, reviewed sha and base, followed by a `Kind: code` line, a `Reviewed: <full sha of HEAD>` line and a `Since:` line; then a passes table with every pass and check and its result or `skipped` and why; in a review that had an earlier code review, a `## Earlier findings` section; then findings grouped as **Blocker**, **Should fix** and **Suggestion**, an empty tier reading `none`. Proposal review SHALL write `Kind: proposal` under its own title.

#### Scenario: Findings file shape
- **WHEN** a review finishes
- **THEN** `orca-findings.md` ends with the three tier sections in that order

#### Scenario: Reviewed sha recorded
- **WHEN** a code review finishes at HEAD `abc…`
- **THEN** the findings file header carries `Kind: code` and `Reviewed: abc…` with the full sha

## ADDED Requirements

### Requirement: Re-review since the recorded sha

Before writing the findings file, a code review SHALL read the earlier one. When it holds `Kind: code` and a `Reviewed: <sha>` that is an ancestor of HEAD, the review SHALL be a re-review: its review paths SHALL be the paths `git diff <sha>` changes minus `reviewExcludes`, every pass and check SHALL be given `Since: <sha>` and read that diff, and the header and the report to the orchestrator SHALL cite `Since: <sha>`. Evidence SHALL still run against the base, and the verifier and gate SHALL still cover the whole diff and tree. When the recorded sha is not an ancestor of HEAD, the review SHALL run in full against the base with `Since: none (<sha> not an ancestor of HEAD)`. With no earlier code review, it SHALL write `Since: none (first review)`.

Each earlier finding SHALL get one status in `## Earlier findings`: `resolved`, `resolved (kept: <reason>)` for a Should fix or Suggestion answered `Keeping it`, `still open`, or `no longer applicable`, each with evidence from the code. A Blocker answered `Keeping it` SHALL be `still open`. Every `still open` finding SHALL be carried into the new tiers at its earlier tier.

#### Scenario: Re-review after a fix commit
- **WHEN** the earlier findings file has `Kind: code`, `Reviewed: abc…` and one Should fix in `src/a.sh`, and one commit since `abc…` changes only `src/a.sh` and fixes it
- **THEN** the review paths are `src/a.sh`, every pass is given `Since: abc…`, the header reads `Since: abc…`, and `## Earlier findings` lists the Should fix as `resolved`

#### Scenario: Finding left unfixed
- **WHEN** an earlier Should fix is still shown by the code
- **THEN** it is `still open` in `## Earlier findings`, it appears under **Should fix**, and the verdict is COMMENT

#### Scenario: Blocker kept
- **WHEN** an earlier Blocker was answered `Keeping it: <reason>` and the code still shows it
- **THEN** it is `still open` and stays a Blocker

#### Scenario: Rebased branch
- **WHEN** the recorded `Reviewed:` sha is not an ancestor of HEAD
- **THEN** the review paths are those since the merge-base with the base, the header reads `Since: none (<sha> not an ancestor of HEAD)`, and every earlier finding still gets a status

#### Scenario: Earlier file is a proposal review
- **WHEN** the findings file holds `Kind: proposal`, or no `Kind:` line
- **THEN** the code review is a first review with `Since: none (first review)` and no `## Earlier findings` section
