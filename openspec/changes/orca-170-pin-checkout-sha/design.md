## Pin

`actions/checkout` v4.4.0 is commit `11d5960a326750d5838078e36cf38b85af677262`, resolved during exploration with `git ls-remote https://github.com/actions/checkout refs/tags/v4 refs/tags/v4.4.0`: both tags are lightweight and name that commit, and `gh api repos/actions/checkout/commits/<sha>` returns it ("backport fixes to releases-v4"). Apply re-runs the `ls-remote` before editing and stops, reporting to the orchestrator, if `v4.4.0` names a different commit.

Line 18 becomes:

```yaml
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0
```

`with: fetch-depth: 0` stays.

## Guard test

`tests/workflows.test.sh`, in the style of the other tests (`fail` from `lib.sh`, reads the checkout through `$ORCA_SRC`):

1. Collects `$ORCA_SRC/.github/workflows/*.yml` and `*.yaml` (nullglob). No file is a failure: the test must not pass vacuously when the directory moves.
2. Scans each file line by line, reading it into an array (`mapfile`) so a check can look at the lines after the current one, and carrying two pieces of state from line to line: an open block scalar and an open flow collection. It does not parse YAML: a parser drops comments, and the version comment is what the check reads.
   - **Normalized line.** The scan reads each line's structure from a normalized copy. In that copy, a quoted key (`"uses"` or `'uses'` followed by optional whitespace and `:`) becomes `uses`, every other `"…"` and `'…'` on the line becomes an empty pair of quotes, and a comment (`#` at the start of the line or after whitespace) is cut off. So `uses` text inside a quoted value (`run: echo "a, uses: b"`) or a comment (`# x, uses: y`) is never taken for a key. Values are always read from the raw line.
   - **Key.** A `uses` key is `uses`, `"uses"` or `'uses'`, optional whitespace, then `:`. So `- uses : <ref>` and `- "uses" : <ref>`, both valid YAML, are found.
   - **Block scalars.** A value is a block scalar when, in the normalized line, the text after a key's `:` or after a bare `- ` is an indicator: `|` or `>`, with optional `-`/`+`/digit flags. The lines that follow are its content while they are blank or indented more than the parent column, which is the key's column, or the dash's column for a bare `- |`. The scan skips content lines, so `uses:` text inside a `run: |` block is never checked. An empty block scalar ends at once, so a sibling `uses:` at the key's column on the next line is still checked.
   - **Flow collections.** A line opens a flow collection when its normalized value, after an optional `- ` and an optional `key: `, starts with `{` or `[`. From that line on, the depth is the count of `{` and `[` minus the count of `}` and `]` on the normalized lines, until it returns to 0. These `uses` keys always fail, naming `file:line`, with a message asking for block style (`- uses: <ref> # vX.Y.Z`): any `uses` key on a line that starts inside a flow collection, and one after `{`, `[` or `,` on the line that opens it. This covers multi-line flow mappings, `- {name: x,` then `uses: actions/j@v1}` and the leading-comma form `, uses: …}`.
   - **Block key.** Outside a flow collection and a block scalar, the scan checks a `uses` key at the start of a line or after `- `. Its value is the raw text after the `:`, trimmed. When the normalized value is empty (`- uses:`, or `- uses: # note`), the value is the next non-blank line, trimmed, provided it is indented more than the key's column; when it is not, the key fails as `uses has no value`. A block-scalar value always fails: inside a block scalar `#` is part of the string, so no version comment is possible. That failure names the ref from the first content line, not the indicator (`uses 'actions/checkout@v4' …`, never `uses '>-' …`).
   - **Quotes.** A leading `"…"` or `'…'` is removed only when nothing inside it is whitespace, so that it wraps the action reference alone. `"owner/repo@<sha>" # v1.0.0` passes. `"owner/repo@<sha> # v1.0.0"` keeps its quotes and fails, because YAML reads that `# v1.0.0` as part of the ref. After the quotes are removed, values starting `./` or `docker://` are skipped.
3. Fails, naming `file:line` and the value, unless the value is pinned. A pinned value is: a reference with no `@`, space or quote before its `@`, then a 40-hex SHA, whitespace, `#`, optional spaces, and `vMAJOR.MINOR.PATCH` followed by whitespace or the end of the line. The comment names the exact release, as the Decisions below ask. The match uses portable `grep -E`, with no `-P`. The pattern is held in a double-quoted variable, so its bracket class reads `[^@ \"']`, not `[^@ "'"'"']`. The regexes live only in the test. This design says what they match, so the two cannot drift.
4. A self-check feeds the matcher strings that must all be rejected, so a matcher that accepts everything fails the test: a tag (`actions/checkout@v4`, bare and quoted), a SHA but no comment, a major-only `# v4` comment, a `# v4.4` comment, an unclosed quote, and a ref quoted together with its comment (`"actions/checkout@<sha> # v4.4.0"`, and the same in single quotes). It also asserts that the pinned form passes bare, double-quoted and single-quoted.
5. The scan of one file is a function, so a second self-check runs it on fixture workflows written under `mktemp -d`.
   - The bad fixture asserts the exact number of failures, and for each case its line and message:
     - Flow mapping: `- {uses: actions/cache@v3}`, the multi-line `- {name: x,` / `uses: actions/j@v1}`, and the leading-comma `- {name: y` / `, uses: actions/k@v1}`.
     - Not a commit SHA, naming the ref:
       - `"uses": actions/a@v1`, `'uses': actions/b@v1`, `- "uses": actions/c@v1` and `- 'uses': actions/d@v1`.
       - `- uses : actions/f@v1` and `- "uses" : actions/g@v1`.
       - `- uses:` with `actions/h@v1` on the next line (not called a flow mapping).
       - `- uses: "actions/i@<sha> # v1.0.0"` and the same in single quotes.
       - An empty `- run: |` followed by the sibling `uses: actions/m@v1` at the key's column.
     - No value: `- uses:` followed by a line indented no more than its key.
     - Block scalar: `uses: >-`, failing with `actions/e@v1` and not `>-`.
   - The good fixture reports nothing. It holds:
     - The pinned block forms: quoted keys, `- uses : <pinned>`, `- "uses" : <pinned>`, `- uses:` with the pinned ref on the next line, `./local` and `docker://alpine`.
     - Lines that only mention `uses`:
       - `run: echo "a, uses: b"`, `run: 'x {uses: y}'` and `with: {args: "a, uses: b"}`.
       - The comment lines `# x, uses: y` and `# - uses: actions/z@v1`, and the trailing comment `name: a # x, uses: c`.
       - A `run: |` block and a `run: >-` block whose content holds `uses: actions/x@v1`, `{uses: y}` and `- uses: z`, and a bare `- |` sequence item whose content holds `uses: actions/x@v1`.

Written with `orca-lc test-lock on`, reason in the commit body, then `test-lock off`. It is committed before the pin and must fail on the tag; the commit that pins makes it pass.

## Decisions

- Pin the current v4 release (v4.4.0), not the latest major (v7.0.1): the ticket is about pinning, and a major bump changes runner and Node requirements this change does not test. — decided by: user (delegated: recommended option)
- Add a guard test so the gate enforces the rule for #15's workflows, rather than only checking the acceptance by hand once. — decided by: user (delegated: recommended option)
- Version comment carries the exact release (`# v4.4.0`), not the major (`# v4`), so a reader can tell what the SHA is without looking it up. — decided by: user (delegated: recommended option)
- Catch `uses` in a flow mapping and under a quoted key (`"uses":`, `'uses':`, after `- ` too), with self-checks for all five forms (PR #284 review comment 4915890592). — decided by: user, from Excalimbito's review
- A `uses:` block scalar fails naming the ref on the next line, not the `>-` indicator (PR #284 review comment 4915890606). — decided by: user, from Excalimbito's review
- The matcher's bracket class is written readably, through a double-quoted pattern variable, instead of `'"'"'` (PR #284 review comment 4915890613). — decided by: user, from Excalimbito's review
- A flow-mapping `uses` fails outright, asking for block style, rather than being parsed for a ref and a trailing comment: the check stays a line scan, and no Orca workflow uses flow style. — decided by: user (confirmed propose's recommendation)
- Fix all four of the local code review's Suggestions on the guard test in this PR: false flow-mapping and block-scalar failures, a space before the colon, a ref on the next line, and a ref quoted with its comment. The review's readability nits stay out. — decided by: user
- The check stays a line scan, carrying block-scalar and flow-collection state between lines, rather than parsing YAML: a parser drops comments, and the version comment is what the check reads (local code review, Suggestion 1). — decided by: propose
- Quoted values and comments are blanked in a normalized copy of the line before the scan reads its structure, rather than adding an exception for each false failure (local code review, Suggestion 1). — decided by: propose
- A block scalar's content ends at its parent column (the key's, or a bare `- |`'s dash), not at the line's indentation, so an empty `run: |` never hides a sibling `uses:` from the check (local code review, Suggestion 1). — decided by: propose
- A multi-line flow mapping fails as a flow mapping too, because the user's flow-mapping decision is about the style, not the line count. The scan tracks the flow collection by bracket depth (local code review, Suggestion 1). — decided by: propose
- The key allows whitespace before its colon (local code review, Suggestion 2). — decided by: propose
- A ref on the line after `uses:` is checked like a ref on the same line and passes when pinned, rather than failing for its layout: YAML allows a comment after it, so the rule can be met there. A `uses:` with nothing more indented after it fails as having no value (local code review, Suggestion 3). — decided by: propose
- A leading quote is removed only when nothing inside it is whitespace, so a ref quoted together with its comment stays quoted and fails (local code review, Suggestion 4). — decided by: propose
- design.md says what the test's regexes match instead of copying them, so the two cannot drift (local code review, design.md finding). — decided by: propose
- Known limits, both failing closed: a quoted value continued onto a following line is blanked one line at a time, so `uses:` text on its continuation line is taken for a key; and unbalanced brackets inside a plain scalar in a flow collection keep the depth open, so a later `uses` is reported as a flow mapping. Both are accepted and not tracked, with no follow-up issue. — decided by: user (confirmed propose's recommendation)
- Automatic pin bumps (Dependabot `github-actions`) stay out of this change and go to the orchestrator as a follow-up. — decided by: user (delegated: recommended option)
