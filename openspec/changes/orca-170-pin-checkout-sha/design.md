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
2. For each line whose first non-blank token is `uses:` or `- uses:`, takes the value and unwraps a leading `"…"` or `'…'` around the action reference. Values starting `./` or `docker://` are skipped.
3. Fails, naming `file:line` and the value, unless the value matches `^[^@ "']+@[0-9a-f]{40}[[:space:]]+#[[:space:]]*v[0-9]+\.[0-9]+\.[0-9]+([[:space:]]|$)` (portable `grep -E`, no `-P`): the comment names the exact release, as the Decisions below ask.
4. A self-check feeds the matcher fixture strings with a tag (`actions/checkout@v4`, bare and quoted), a SHA but no comment, a major-only `# v4` and a `# v4.4` comment, and an unclosed quote, and asserts all are rejected, so a matcher that accepts everything fails the test; it also asserts the pinned form passes bare, double-quoted and single-quoted.

Written with `orca-lc test-lock on`, reason in the commit body, then `test-lock off`. It is committed before the pin and must fail on the tag; the commit that pins makes it pass.

## Decisions

- Pin the current v4 release (v4.4.0), not the latest major (v7.0.1): the ticket is about pinning, and a major bump changes runner and Node requirements this change does not test. — decided by: user (delegated: recommended option)
- Add a guard test so the gate enforces the rule for #15's workflows, rather than only checking the acceptance by hand once. — decided by: user (delegated: recommended option)
- Version comment carries the exact release (`# v4.4.0`), not the major (`# v4`), so a reader can tell what the SHA is without looking it up. — decided by: user (delegated: recommended option)
- Automatic pin bumps (Dependabot `github-actions`) stay out of this change and go to the orchestrator as a follow-up. — decided by: user (delegated: recommended option)
