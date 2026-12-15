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
2. Scans each file line by line. It reads the file into an array with a `while IFS= read -r` loop (not `mapfile`: macOS ships bash 3.2), so a check can look at the lines after the current one. Three pieces of state carry from line to line: an open block scalar, an open flow collection, and the last line inside a flow collection that held more than a comment. It does not parse YAML: a parser drops comments, and the version comment is what the check reads.
   - **Normalized line.** The scan reads each line's structure from a normalized copy. In that copy, a quoted key (`"uses"` or `'uses'` followed by optional whitespace and `:`) becomes `uses`, every other quoted string on the line becomes an empty pair of quotes, a verbatim tag (`!<…>`, read up to its `>`) becomes `!<>` where a node can start (the places listed under Quotes), and a comment (`#` at the start of the line or after whitespace) is cut off. A verbatim tag may hold `,`, `#`, quotes and brackets, so its text is never read as structure: `- {name: !<a]> n,` keeps the collection open. Elsewhere `!<` is plain text, so `{name: a!<b, uses: <ref>>}` keeps its `uses` key. So `uses` text inside a quoted value (`with: {args: "a, uses: b"}`) or a comment (`# x, uses: y`) is never taken for a key. Values are always read from the raw line.
   - **Quotes.** A `"` or `'` opens a quoted string only where YAML can start a node:
     - at the start of the line, after its indentation, or after a document-start marker (`---` at the line's start, then whitespace);
     - after `- `, `? ` or `: ` (the indicator, then whitespace);
     - after `{`, `[` or `,`, with optional whitespace;
     - directly after a `:` that follows a quoted string, `]` or `}` (`{"a":"b"}`);
     - after node properties (a `!tag`, a verbatim `!<…>` tag or an `&anchor`, then whitespace) at one of the places above.
     Anywhere else the quote is a plain character, as in YAML. So `- {name: Bob's step, uses: <ref>}` keeps its `uses` key, and `run: echo "a, uses: b"` is plain text with no key in it, which YAML reads the same way.
     Inside a flow collection, a quote at the start of a line is read against the last line of the collection that held more than a comment. It opens a string only when that line ended where a node can start (`{`, `[`, `,`, `: `). Otherwise it continues a plain scalar from that line, so in `- {name: Bob` / `'s step, uses: <ref>}` the `uses` key is found.
     A quoted string that is not closed on its line fails, naming `file:line`, with a message asking to close it on the line or to use a block scalar (`|` or `>`). A line scan cannot follow a string onto the next line: a `#` or a bracket inside it would be read as structure.
   - **Key.** A `uses` key is `uses`, `"uses"` or `'uses'`, optional whitespace, then `:`. Node properties before it (`!tag`, `&anchor` or a verbatim `!<…>` tag, each followed by whitespace) are read through. A verbatim tag holds any character up to its `>`, so `!<tag:yaml.org,2002:str>`, whose comma no other tag may hold, is read through too. So `- uses : <ref>`, `- "uses" : <ref>`, `- &step uses: <ref>` and `- !<tag:yaml.org,2002:str> uses: <ref>`, all valid YAML, are found.
   - **Unreadable keys.** A key the scan cannot read as `uses` or not fails, naming `file:line`, with a message asking for the key to be written plainly. Each of these can spell `uses` in YAML:
     - an explicit key: `?` followed by whitespace or the end of the line, at the start of the line (after any `- `), or after `{`, `[` or `,`;
     - an alias used as a key: `*name`, optional whitespace, then `:`, at the same places;
     - a double-quoted key that holds a `\` escape (`"\x75ses":`).
   - **Block scalars.** A value is a block scalar when, in the normalized line, the text after a key's `:` or after a bare `- ` is an indicator: `|` or `>`, with optional `-`/`+`/digit flags. The lines that follow are its content while they are blank or indented more than the parent column, which is the key's column, or the dash's column for a bare `- |`. The scan skips content lines, so `uses:` text inside a `run: |` block is never checked. An empty block scalar ends at once, so a sibling `uses:` at the key's column on the next line is still checked.
   - **Flow collections.** A line opens a flow collection when its normalized value, after either a document-start marker (`---` at the line's start, then whitespace) or an optional `- ` and an optional `key: `, and then optional node properties, starts with `{` or `[`. So a workflow written as one flow mapping on its `---` line (`--- {on: push, jobs: …}`, or `--- !!map {…}`) opens a collection. From that bracket on, the depth is the count of `{` and `[` minus the count of `}` and `]` on the normalized lines, until it returns to 0. Brackets before the opening one, in the key, are not counted, so `a}b: {x: y,` opens a collection that the next line is still inside. A plain scalar in a flow collection cannot hold a bracket, so in valid YAML every counted bracket is structure. These `uses` keys fail, naming `file:line`, with a message asking for block style (`- uses: <ref> # vX.Y.Z`): any `uses` key on a line that starts inside a flow collection, and one after `{`, `[` or `,` (and any node properties) on the line that opens it. This covers multi-line flow mappings, `- {name: x,` then `uses: actions/j@v1}` and the leading-comma form `, uses: …}`. The line that opens a collection is still checked as a block line below, so a `uses` key whose value is the collection is found. The flow-mapping shapes this misses are listed under Known limits.
   - **Block key.** Outside a flow collection and a block scalar, the scan checks a `uses` key at the start of a line or after `- `. Its value is the raw text after the `:`, trimmed. The value is read after the same key matched on the raw line, bare or quoted, with the same node properties. When the raw line does not match although the normalized line did, the key fails as unreadable, rather than taking the whole raw line as the value.
     - **No value on the line.** When the normalized value is empty (`- uses:`, or `- uses: # note`), the value is the next line that is neither blank nor a comment line (`#` as its first non-blank character), trimmed. It must be indented more than the key's column; when it is not, the key fails as `uses has no value`. Comment lines are skipped as YAML skips them, so `# note` before a pinned ref passes, and a pinned-looking comment before an unpinned ref does not hide the ref.
     - **Block scalar.** A block-scalar value always fails: inside a block scalar `#` is part of the string, so no version comment is possible. That failure names the ref from the next non-blank line, its first content line, not the indicator (`uses 'actions/checkout@v4' …`, never `uses '>-' …`). This look-ahead skips no comment lines, since inside a block scalar a `#` line is content. It is a separate look-ahead from the one for no value.
     - **Flow collection.** A value that starts with `{` or `[`, on the key's line or on the next line, always fails naming the value, with a message that `uses` takes one action reference written on one line as `<ref> # vX.Y.Z`. It is never matched against the pin: `[actions/b@<sha> # v1.0.0` would match it.
   - **Quoted refs.** A leading `"…"` or `'…'` is removed only when nothing inside it is whitespace, so that it wraps the action reference alone. `"owner/repo@<sha>" # v1.0.0` passes. `"owner/repo@<sha> # v1.0.0"` keeps its quotes and fails, because YAML reads that `# v1.0.0` as part of the ref. After the quotes are removed, values starting `./` or `docker://` are skipped.
3. Fails, naming `file:line` and the value, unless the value is pinned. A pinned value is: a reference with no `@`, space or quote before its `@`, then a 40-hex SHA, whitespace, `#`, optional spaces, and `vMAJOR.MINOR.PATCH` followed by whitespace or the end of the line. The comment names the exact release, as the Decisions below ask. The match uses portable `grep -E`, with no `-P`. The pattern is held in a double-quoted variable, so its bracket class reads `[^@ \"']`, not `[^@ "'"'"']`. The regexes live only in the test. This design says what they match, so the two cannot drift.
4. A self-check feeds the matcher strings that must all be rejected, so a matcher that accepts everything fails the test: a tag (`actions/checkout@v4`, bare and quoted), a SHA but no comment, a major-only `# v4` comment, a `# v4.4` comment, an unclosed quote, and a ref quoted together with its comment (`"actions/checkout@<sha> # v4.4.0"`, and the same in single quotes). It also asserts that the pinned form passes bare, double-quoted and single-quoted.
5. The scan of one file is a function, so a second self-check runs it on fixture workflows written under `mktemp -d`.
   - The bad fixture asserts the exact number of failures (32), and for each case its line and message:
     - Flow mapping:
       - `- {uses: actions/cache@v3}`, the multi-line `- {name: x,` / `uses: actions/j@v1}`, and the leading-comma `- {name: y` / `, uses: actions/k@v1}`.
       - An apostrophe in a plain scalar: `- {name: Bob's step, uses: actions/n@v1}`.
       - A plain scalar continued onto a line that starts with a quote: `- {name: Bob` / `'s step, uses: actions/q@v1, run: 'x'}`, failing on the second line.
       - A bracket in the key before the collection: `a}b: {x: y,` / `, uses: actions/r@v1}`, failing on the second line.
       - Node properties before the key: `- {!!str uses: actions/t@v1}`.
       - A verbatim tag that holds a comma before the collection: `- !<tag:yaml.org,2002:map> {uses: actions/z@v1}`.
       - A bracket inside a verbatim tag: `- {name: !<a]> n,` / `id: i, uses: actions/aa@v1}`, failing on the second line.
       - `!<` inside a plain scalar, which is not a tag: `- {name: a!<b, uses: actions/ab@v1>}`.
       - A flow mapping on the document-start line: `--- {on: push, jobs: {j: {runs-on: ubuntu-latest, steps: [{uses: actions/ac@v1}]}}}` and `--- !!map {uses: actions/ad@v1}`, each at the line's start.
     - Not a commit SHA, naming the ref:
       - `"uses": actions/a@v1`, `'uses': actions/b@v1`, `- "uses": actions/c@v1` and `- 'uses': actions/d@v1`.
       - `- uses : actions/f@v1` and `- "uses" : actions/g@v1`.
       - `- uses:` with `actions/h@v1` on the next line (not called a flow mapping).
       - `- uses: "actions/i@<sha> # v1.0.0"` and the same in single quotes.
       - An empty `- run: |` followed by the sibling `uses: actions/m@v1` at the key's column.
       - `- uses:`, then the pinned-looking comment line `#actions/o@<sha> # v1.0.0`, then `actions/o@v1`: failing on the key's line, naming `actions/o@v1`.
       - Node properties before the key: `- &s uses: actions/s@v1`, and a verbatim tag that holds a comma: `- !<tag:yaml.org,2002:str> uses: actions/y@v1`.
     - No value: `- uses:` followed by a line indented no more than its key.
     - Block scalar: `uses: >-`, failing with `actions/e@v1` and not `>-`.
     - Flow collection as the value: `- uses: [actions/p@v1]`, naming `[actions/p@v1]`.
     - Unreadable key: the explicit key `- ? uses` / `: actions/u@v1` (failing on the `?` line), the escaped key `- "\x75ses": actions/v@v1` (the backslash reaching the file as written), and the alias key `- *k : actions/w@v1`.
     - Quoted string not closed on its line: `- {name: "a` / `b #c", uses: actions/x@v1}`, failing once, on its first line. It is the fixture's last case: the depth it leaves open would turn every later case into a flow mapping.
   - The good fixture reports nothing. It holds:
     - The pinned block forms: quoted keys, `- uses : <pinned>`, `- "uses" : <pinned>`, `- uses:` with the pinned ref on the next line, `- uses:` then a `# note` comment line then the pinned ref, `- &c uses: <pinned>`, `- !<tag:yaml.org,2002:str> uses: <pinned>`, `./local` and `docker://alpine`.
     - An apostrophe in a plain scalar outside a flow collection: `- name: Bob's step`.
     - Lines that only mention `uses`:
       - `run: echo "a, uses: b"`, `run: 'x {uses: y}'`, `with: {args: "a, uses: b"}`, and the JSON-like `with: {"a":"b, uses: c"}`.
       - The comment lines `# x, uses: y` and `# - uses: actions/z@v1`, and the trailing comment `name: a # x, uses: c`.
       - A `run: |` block and a `run: >-` block whose content holds `uses: actions/x@v1`, `{uses: y}` and `- uses: z`, and a bare `- |` sequence item whose content holds `uses: actions/x@v1`.

### Known limits

The guard is a line scan, not a YAML parser. It catches the unpinned `uses` refs that workflows are actually written with: block style, the flow shapes above, and quoted keys and values. It does not claim to catch YAML written to evade it; review on the PR covers that. So some valid YAML is read wrongly. Two kinds of limit follow.

**Failing closed.** These give the file a failure it should not get, never a pass:

- A quoted string continued onto the next line, which is valid YAML, fails as not closed on its line.
- Outside a flow collection, a quote at the start of a line opens a string even when the line continues a plain scalar from the line above (`name: Bob` / `'s step`). Closed on its line, the string is blanked; the line holds no key either way. Not closed, it fails as above.
- A plain scalar continued onto a line that starts with `{` or `[` is read as opening a flow collection. While its brackets stay unbalanced, later `uses` keys fail as flow mappings, except the quoted key under Failing open below.
- A `uses` value written with node properties or as an alias (`!!str <ref>`, `&a <ref>`, `*ref`) fails as not a commit SHA. The scan does not resolve aliases.
- A double-quoted key with an escape fails as unreadable whatever it spells (`env: {"A\tB": x}`).

**Failing open, accepted.** These hide a `uses` key from the scan, so an unpinned ref passes. Each item gives the reason it is accepted:

- A sequence nested in a list item: `- - uses: <ref>`, `-   - uses: <ref>` and `- - {uses: <ref>}`. A step is a mapping, so a nested sequence under `steps` is not a step; actionlint rejects it.
- A flow mapping after a key that holds `:`, `[` or `{`, or starts with `-`: `a:b: {…}`, `a[0]: {…}`, `a{b: {…}`, `-a: {…}`. A `uses` key sits in a step or in a job. The keys above a step are `jobs`, a job id and `steps`, and those above a job are `jobs` and a job id. A job id starts with a letter or `_` and holds only letters, digits, `-` and `_`, so none of these keys can be one. A multi-line flow mapping after such a key can also pass with a pinned ref; with an unpinned ref its `uses` line fails as not a commit SHA.
- An empty key: `m:` / `  : {uses: <ref>}`. An empty key is no job id and no workflow key.
- A quoted `uses` key inside the false collection of "Failing closed" item 3, on a line after one that does not end where a node can start: the quote is read as continuing a plain scalar. A workflow has to continue a plain scalar onto a `{` or `[` line and then quote a later key to reach it.
- A shorthand tag holding `:` on a key whose value is a flow collection (`!a:b steps: [{uses: <ref>}]`): the collection is not seen. A workflow has to put a custom tag on a workflow key to reach it.

Written with `orca-lc test-lock on`, reason in the commit body, then `test-lock off`. It is committed before the pin and must fail on the tag; the commit that pins makes it pass.

## Decisions

- Pin the current v4 release (v4.4.0), not the latest major (v7.0.1): the ticket is about pinning, and a major bump changes runner and Node requirements this change does not test. — decided by: user (delegated: recommended option)
- Add a guard test so the gate enforces the rule for #15's workflows, rather than only checking the acceptance by hand once. — decided by: user (delegated: recommended option)
- Version comment carries the exact release (`# v4.4.0`), not the major (`# v4`), so a reader can tell what the SHA is without looking it up. — decided by: user (delegated: recommended option)
- Catch `uses` in a flow mapping and under a quoted key (`"uses":`, `'uses':`, after `- ` too), with self-checks for all five forms (PR #284 review comment 4915890592). — decided by: user, from Excalimbito's review
- A `uses:` block scalar fails naming the ref on the next line, not the `>-` indicator (PR #284 review comment 4915890606). — decided by: user, from Excalimbito's review
- The matcher's bracket class is written readably, through a double-quoted pattern variable, instead of `'"'"'` (PR #284 review comment 4915890613). — decided by: user, from Excalimbito's review
- A flow-mapping `uses` fails outright, asking for block style, rather than being parsed for a ref and a trailing comment: the check stays a line scan, and no Orca workflow uses flow style. — decided by: user (confirmed propose's recommendation). Round 3: "outright" holds except for the accepted fail-open shapes in "Known limits".
- Fix all four of the local code review's Suggestions on the guard test in this PR: false flow-mapping and block-scalar failures, a space before the colon, a ref on the next line, and a ref quoted with its comment. The review's readability nits stay out. — decided by: user
- The check stays a line scan, carrying block-scalar and flow-collection state between lines, rather than parsing YAML: a parser drops comments, and the version comment is what the check reads (local code review, Suggestion 1). — decided by: propose
- Quoted values and comments are blanked in a normalized copy of the line before the scan reads its structure, rather than adding an exception for each false failure (local code review, Suggestion 1). — decided by: propose
- A block scalar's content ends at its parent column (the key's, or a bare `- |`'s dash), not at the line's indentation, so an empty `run: |` never hides a sibling `uses:` from the check (local code review, Suggestion 1). — decided by: propose
- A multi-line flow mapping fails as a flow mapping too, because the user's flow-mapping decision is about the style, not the line count. The scan tracks the flow collection by bracket depth (local code review, Suggestion 1). — decided by: propose
- The key allows whitespace before its colon (local code review, Suggestion 2). — decided by: propose
- A ref on the line after `uses:` is checked like a ref on the same line and passes when pinned, rather than failing for its layout: YAML allows a comment after it, so the rule can be met there. A `uses:` with nothing more indented after it fails as having no value (local code review, Suggestion 3). — decided by: propose
- A leading quote is removed only when nothing inside it is whitespace, so a ref quoted together with its comment stays quoted and fails (local code review, Suggestion 4). — decided by: propose
- design.md says what the test's regexes match instead of copying them, so the two cannot drift (local code review, design.md finding). — decided by: propose
- Known limits, both failing closed: a quoted value continued onto a following line is blanked one line at a time, so `uses:` text on its continuation line is taken for a key; and unbalanced brackets inside a plain scalar in a flow collection keep the depth open, so a later `uses` is reported as a flow mapping. Both are accepted and not tracked, with no follow-up issue. — decided by: user (confirmed propose's recommendation). Replaced by the round-2 list in "Known limits": the first limit failed open inside a flow collection (`{name: "a` / `b #c", uses: …}`), and the second cannot occur in valid YAML.
- Automatic pin bumps (Dependabot `github-actions`) stay out of this change and go to the orchestrator as a follow-up. — decided by: user (delegated: recommended option)
- Fix all three fail-open shapes the round-2 local review found in this PR: an apostrophe in a plain scalar hiding a later `uses`, a comment line read as the value of an empty `uses:`, and a `uses` value that opens a flow collection. — decided by: user
- A quote opens a quoted string only where YAML can start a node; anywhere else it is a plain character. Treating every quote as an opener is what hid the `uses` after `Bob's` (round-2 local review, Suggestion on tests/workflows.test.sh:38-45). — decided by: propose
- Inside a flow collection, a quote at the start of a line opens a string only when the collection's previous line ended where a node can start; otherwise it continues a plain scalar. Without this rule, `- {name: Bob` / `'s step, uses: …}` hides the key the same way (round-2 local review, same Suggestion). — decided by: propose
- A quoted string not closed on its line fails outright instead of being blanked to the end of the line. The old first known limit failed open inside a flow collection, and following a string across lines would need a third kind of state with its own fail-open cases (round-2 local review, known-limits claim). — decided by: user (confirmed propose's recommendation)
- Brackets are counted from the collection's opening bracket on, so a `}` or `]` in the key before it (`a}b: {x: y,`) no longer closes the collection early and hides a leading-comma `uses`. Found while checking the known limits (round-2 local review, known-limits claim). — decided by: propose
- The look-ahead after an empty `uses:` skips comment lines, as YAML does. The block-scalar look-ahead skips none, since a `#` line there is content. The two are separate look-aheads (round-2 local review, Suggestion on tests/workflows.test.sh:93-94). — decided by: propose
- A `uses` value that starts with `{` or `[` fails outright, naming it, instead of being matched against the pin, which `[actions/b@<sha> # v1.0.0` would pass. The line that opens a flow collection is checked as a block line too (round-2 local review, Suggestion on tests/workflows.test.sh:77-86). — decided by: propose
- Node properties before a key are read through, so `- &step uses: <ref>` is checked. An explicit key (`? `), an alias as a key and a double-quoted key with an escape fail outright as unreadable. These are fail-open shapes beyond the three the review named, found while settling the fixes; each can spell `uses` (round-2 local review, known-limits claim). — decided by: user (confirmed propose's recommendation)
- The round-2 known limits replace the earlier two, and each fails closed. — decided by: user (confirmed propose's recommendation). Round 3: the list left out shapes that fail open; "Known limits" now lists those apart, as accepted. Round 4: the third round-2 limit fails open too, for a quoted key.
- The round-2 fix folds in three of the review's complexity Suggestions, because it rewrites the same lines: `flow_open` is tested once per line, and its match length is kept for counting brackets; the empty-value and block-scalar look-aheads are split; and the quoted key's length is taken from the match, not the bare `6`. The uses key written three ways and `grep`/`sed` against `=~` stay as they are, because the fix does not touch them. — decided by: propose
- Round 3 of the local code review: fix the two Should-fix fail-open shapes (a flow mapping on the `---` line, a verbatim tag holding a comma), and list the rest in "Known limits" as accepted fail-open shapes, instead of fixing them. — decided by: user ("Fix 1–2, list the rest")
- A document-start marker followed by whitespace is read like a line start: a flow collection right after it opens one, and a quote or verbatim tag right after it starts a node. Both `---` shapes the review named are covered by one rule in `flow_open` (round-3 local review, Should fix on tests/workflows.test.sh:21). — decided by: propose
- A verbatim tag at a node start becomes `!<>` in the normalized line, as a quoted string becomes `""`, and node properties accept `!<…>` up to its `>` on the raw line too. Only widening the property pattern would leave a bracket inside the tag (`!<a]>`) counted as structure: `- {name: !<a]> n,` / `id: i, uses: actions/checkout@v4}` closes the collection early and hides the `uses`, which actionlint 1.7.12 accepts. A third shape from the same cause, found while prototyping the fix (round-3 local review, Should fix on tests/workflows.test.sh:13). — decided by: propose
- The round-3 fix folds in one complexity Suggestion, because it touches the same line: the `raw_key` match is checked, and a mismatch fails as an unreadable key (round-3 local review, Suggestion on tests/workflows.test.sh:143). The other complexity Suggestions stay as they are. — decided by: propose
- Known limits keeps its fail-closed limits and lists the accepted fail-open shapes apart, each with the reason it is accepted, instead of claiming every limit fails closed (round-3 local review, Should fix on design.md:72-80). — decided by: user ("list the rest")
- Round 4 of the local code review: no code change and no new fix. "Known limits" states the guard's scope: a line scan that catches unpinned refs as workflows are written, not YAML written to evade it, which review on the PR covers. The two round-4 fail-open shapes are listed as accepted, and the claims that no missed shape can be a step, or that every listed limit fails closed, are withdrawn. This ends the round-by-round patching: three review rounds in a row found new shapes, and each fix made the scan harder to read. — decided by: user ("Stop: scope + list")
