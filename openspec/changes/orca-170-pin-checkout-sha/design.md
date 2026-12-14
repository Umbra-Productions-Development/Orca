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
2. Finds every `uses` key: bare, double-quoted (`"uses":`) or single-quoted (`'uses':`), at the start of a line, after `- `, or inside a flow mapping (after `{` or `,`, as in `- {uses: actions/cache@v3}`). The line regex is `(^[[:space:]]*(-[[:space:]]+)?|[{,][[:space:]]*)(uses|"uses"|'uses'):`, `grep -E` with no backreferences. For a block-style key it takes the value and unwraps a leading `"…"` or `'…'` around the action reference. Values starting `./` or `docker://` are skipped.
   - A `uses` key inside a flow mapping always fails, naming `file:line`: the message says to write it as a block mapping (`- uses: <ref> # vX.Y.Z`). A version comment cannot sit inside a one-line flow mapping, so the check does not parse one.
   - A block-scalar value (`|` or `>`, with optional `-`/`+`/digit indicators and an optional trailing comment) always fails: inside a block scalar `#` is part of the string, so no version comment is possible. The failure names the ref from the next non-blank line, not the indicator (`uses 'actions/checkout@v4' …`, never `uses '>-' …`).
3. Fails, naming `file:line` and the value, unless the value matches `^[^@ "']+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|$)` (portable `grep -E`, no `-P`): the comment names the exact release, as the Decisions below ask. The pattern is held in a double-quoted variable, so its bracket class reads `[^@ \"']`, not `[^@ "'"'"']`.
4. A self-check feeds the matcher fixture strings with a tag (`actions/checkout@v4`, bare and quoted), a SHA but no comment, a major-only `# v4` and a `# v4.4` comment, and an unclosed quote, and asserts all are rejected, so a matcher that accepts everything fails the test; it also asserts the pinned form passes bare, double-quoted and single-quoted.
5. The scan of one file is a function, so a second self-check runs it on a fixture workflow written under `mktemp -d` and asserts a failure for each of: `- {uses: actions/cache@v3}`, `"uses": actions/a@v1`, `'uses': actions/b@v1`, `- "uses": actions/c@v1`, `- 'uses': actions/d@v1`, and a `uses: >-` block scalar whose failure names its ref (`actions/e@v1`) and not `>-`. The same forms written pinned in block style (quoted keys included) pass.

Written with `orca-lc test-lock on`, reason in the commit body, then `test-lock off`. It is committed before the pin and must fail on the tag; the commit that pins makes it pass.

## Decisions

- Pin the current v4 release (v4.4.0), not the latest major (v7.0.1): the ticket is about pinning, and a major bump changes runner and Node requirements this change does not test. — decided by: user (delegated: recommended option)
- Add a guard test so the gate enforces the rule for #15's workflows, rather than only checking the acceptance by hand once. — decided by: user (delegated: recommended option)
- Version comment carries the exact release (`# v4.4.0`), not the major (`# v4`), so a reader can tell what the SHA is without looking it up. — decided by: user (delegated: recommended option)
- Catch `uses` in a flow mapping and under a quoted key (`"uses":`, `'uses':`, after `- ` too), with self-checks for all five forms (PR #284 review comment 4915890592). — decided by: user, from Excalimbito's review
- A `uses:` block scalar fails naming the ref on the next line, not the `>-` indicator (PR #284 review comment 4915890606). — decided by: user, from Excalimbito's review
- The matcher's bracket class is written readably, through a double-quoted pattern variable, instead of `'"'"'` (PR #284 review comment 4915890613). — decided by: user, from Excalimbito's review
- A flow-mapping `uses` fails outright, asking for block style, rather than being parsed for a ref and a trailing comment: the check stays a line scan, and no Orca workflow uses flow style. — decided by: propose, carrying out the user's decision above (open to the orchestrator)
- Automatic pin bumps (Dependabot `github-actions`) stay out of this change and go to the orchestrator as a follow-up. — decided by: user (delegated: recommended option)
