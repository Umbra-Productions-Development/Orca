## ADDED Requirements

### Requirement: Publish posts one review only with --yes

`orca-lc review publish <ticket>` SHALL build one GitHub review from the ticket worktree's `<gitdir>/orca-findings.md` for the ticket branch's open PR. Without `--yes` it SHALL print the preview (event, body, each inline comment's location and tier) and post nothing. With `--yes` it SHALL post the review, all its comments included, in one API call, pinned with `commit_id` to the reviewed sha.

#### Scenario: Preview without --yes
- **WHEN** `review publish T-1` runs with a valid findings file and open PR
- **THEN** it prints the preview, exits 0, and makes no POST

#### Scenario: Post with --yes
- **WHEN** `review publish T-1 --yes` runs with the same inputs
- **THEN** exactly one POST to the PR's reviews endpoint is made, carrying every inline comment

### Requirement: Verdict and comment shape

The review event SHALL be `APPROVE` when the findings file's Blocker and Should fix tiers are both `none`, otherwise `COMMENT`. The body SHALL open with ``Reviewed at `<sha>` against `<base>`: <event>``, followed by the findings file's passes table. Each inline comment SHALL open with `**Blocker** — `, `**Should fix** — ` or `**Suggestion** — `.

#### Scenario: Only suggestions
- **WHEN** Blocker and Should fix are `none` and Suggestion holds a finding
- **THEN** the event is `APPROVE`

#### Scenario: A should-fix
- **WHEN** Should fix holds a finding
- **THEN** the event is `COMMENT` and that finding's comment opens `**Should fix** — `

### Requirement: Findings outside the diff go to the body

A finding SHALL be an inline comment only on lines within the diff's hunks. A range inside one hunk SHALL be a multi-line comment; a range that is not SHALL be anchored at its last line when that line is in a hunk. A finding at `—`, at a path not in the diff, or with no anchor line in a hunk SHALL be listed in the body under `### Findings outside the diff`, opening with its tier.

#### Scenario: Line outside the diff
- **WHEN** a finding points at a line of a changed file outside every hunk
- **THEN** it appears in the body's outside-the-diff section and not as an inline comment

### Requirement: Publish refuses unsafe posts

`review publish` SHALL exit non-zero and post nothing, with or without `--yes`, when: no single worktree matches the ticket; the findings file is missing or does not parse; the ticket branch has no open PR; the findings sha is not the PR's head sha; the PR's author is the gh user; or the gh user has already posted a review on the PR at the reviewed sha.

#### Scenario: Stale findings
- **WHEN** the PR's head sha differs from the findings file's sha
- **THEN** the command exits 1 saying to re-review first

#### Scenario: Own PR
- **WHEN** the PR's author is the gh user
- **THEN** the command exits 1 and names the findings file the review stays in

#### Scenario: Already published
- **WHEN** a review by the gh user at the reviewed sha exists on the PR
- **THEN** the command exits 1 saying it was already published
