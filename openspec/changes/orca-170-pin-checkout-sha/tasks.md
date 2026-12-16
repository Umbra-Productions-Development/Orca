## 1. Guard test

- [x] 1.1 `tests/workflows.test.sh` as in design.md "Guard test" (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 1.2 Confirm it fails on the current `actions/checkout@v4`, naming `secrets.yml:18`; say so in the commit body.

## 2. Pin

- [x] 2.1 Re-run `git ls-remote https://github.com/actions/checkout refs/tags/v4.4.0`; stop and report if it does not name `11d5960a326750d5838078e36cf38b85af677262`.
- [x] 2.2 `.github/workflows/secrets.yml:18`: `actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0`.
- [x] 2.3 `orca-lc test-affected` passes `tests/workflows.test.sh`, then `orca-lc gate` passes.

## 3. Review suggestions

- [x] 3.1 `tests/workflows.test.sh`: unwrap a quoted `uses:` value before matching, require a full `# vMAJOR.MINOR.PATCH` comment, and extend the self-checks to both (`orca-lc test-lock on`, reason in commit body, `test-lock off`).
- [x] 3.2 `tests/workflows.test.sh`: find the `uses` key bare, quoted and in a flow mapping; fail a flow-mapping `uses` asking for block style; fail a block-scalar `uses` naming the ref on the next line; hold the pattern in a double-quoted variable; move the per-file scan into a function and add the fixture self-check, all as in design.md "Guard test" steps 2–5 (`orca-lc test-lock on`, reason in commit body citing PR #284 review comments 4915890592, 4915890606, 4915890613, `test-lock off`).
- [x] 3.3 Confirm the review's scratch fixture (comment 4915890592) now fails five times, and a `uses: >-` fixture names its ref; say so in the commit body. Then `orca-lc test-affected` and `orca-lc gate` pass.

## 4. Local review suggestions

- [x] 4.1 `tests/workflows.test.sh`: add the self-checks first. Add the quoted ref-and-comment strings to the matcher check (design.md "Guard test" step 4), and every new bad and good case to the fixture check (step 5), each bad case asserting its line and message. Confirm they fail against the current `scan`, and list in the commit body which cases fail. (`orca-lc test-lock on`, reason in commit body citing the local code review's Suggestions 1–4, `test-lock off`.)
- [x] 4.2 `tests/workflows.test.sh`: rewrite `scan` and `unquote` as in step 2: the normalized line, the key with optional whitespace before `:`, the block-scalar and flow-collection state, the ref on the next line, the no-value failure, and quotes removed only around a ref with no whitespace inside. Change no assertion from 4.1. (`orca-lc test-lock on`, reason in commit body, `test-lock off`.)
- [x] 4.3 Confirm the review's reproductions now behave as step 5 says, and say so in the commit body: `run: echo "a, uses: b"`, `# x, uses: y`, a `uses:` line inside `run: |`, `- uses : …`, `- "uses" : …`, `- uses:` with its ref on the next line, and `"…@<sha> # v1.0.0"`. Then `orca-lc test-affected` and `orca-lc gate` pass. (Passed on 2026-12-15: `orca-lc test-affected` ran `tests/workflows.test.sh`, and `orca-lc gate` passed 31/31 test files.)

## 5. Round-2 local review

- [x] 5.1 `tests/workflows.test.sh`: add the self-checks first. Add every new bad and good case of design.md "Guard test" step 5 to the fixture check: each bad case asserts its line and message, and the failure count becomes 26. The unclosed-quote case goes last. The bad cases include the three fail-open shapes (`Bob's` in a flow mapping, the pinned-looking comment line after an empty `- uses:`, `- uses: [actions/p@v1]`). The good cases include `- uses:` then `# note` then a pinned ref. Confirm the new cases fail against the current `scan`, and list in the commit body which cases fail. (`orca-lc test-lock on`, reason in commit body citing the round-2 local review, `test-lock off`.)
- [x] 5.2 `tests/workflows.test.sh`: change `normalize` and `scan` as in step 2. Quotes open only at a node start, with the previous flow line as context at a line start inside a collection. A quoted string not closed on its line fails. Node properties are read through before a key. Unreadable keys fail. Brackets are counted from the opening bracket. The flow-opening line is checked as a block line. The empty-value look-ahead skips comment lines and is separate from the block-scalar one. A flow-collection value fails. Change no assertion from 5.1. (`orca-lc test-lock on`, reason in commit body, `test-lock off`.)
- [x] 5.3 Confirm the round-2 review's reproductions now behave as step 5 says, and say so in the commit body: `- {name: Bob's step, uses: actions/checkout@v4}`, `- uses:` / `#actions/checkout@<sha> # v4.4.0` / `actions/checkout@v4`, `- uses:` / `# note` / a pinned ref, and `- uses: [actions/b@v4]`. Then `orca-lc test-affected` and `orca-lc gate` pass. (Passed on 2026-12-15: `orca-lc test-affected` ran `tests/workflows.test.sh`, and `orca-lc gate` passed 31/31 test files.)

## 6. Round-3 local review

- [x] 6.1 `tests/workflows.test.sh`: add the self-checks first. Add the six new bad cases of design.md "Guard test" step 5 to the fixture check, before the unclosed-quote case, which stays last: the verbatim tag holding a comma (as a block key and before a flow mapping), the bracket inside a verbatim tag, `!<` inside a plain scalar, and the two flow mappings on a `---` line at the line's start. Each asserts its line and message, and the failure count becomes 32. Add `- !<tag:yaml.org,2002:str> uses: <pinned>` to the good fixture. Confirm the new cases fail against the current `scan`, and list in the commit body which cases fail. (`orca-lc test-lock on`, reason in commit body citing the round-3 local review, `test-lock off`.)
- [x] 6.2 `tests/workflows.test.sh`: change `normalize`, `node_start` and `scan` as in step 2. A verbatim tag at a node start becomes `!<>` in the normalized line. Node properties accept `!<…>` up to its `>`. A `---` marker and whitespace at the line's start is read like a line start, and a flow collection after it opens one. A `raw_key` mismatch fails as an unreadable key. Change no assertion from 6.1. (`orca-lc test-lock on`, reason in commit body, `test-lock off`.)
- [x] 6.3 Confirm the round-3 review's reproductions now fail, and say so in the commit body: `--- {on: push, jobs: {j: {runs-on: ubuntu-latest, steps: [{uses: actions/checkout@v4}]}}}`, the same after `--- !!map`, `- !<tag:yaml.org,2002:str> uses: actions/checkout@v4` and `- !<tag:yaml.org,2002:map> {uses: actions/checkout@v4}` under `steps:`. Confirm the shapes under Known limits "Failing open, accepted" still pass, as listed. Then `orca-lc test-affected` and `orca-lc gate` pass. (Passed on 2026-12-15: `orca-lc test-affected` ran `tests/workflows.test.sh`, and `orca-lc gate` passed 31/31 test files.)

## 7. Round-5 local review

- [x] 7.1 `tests/workflows.test.sh`: the header (:1-2) and the comment on `scan` (:109-110) state the line-scan scope that design.md "Known limits" and proposal.md state: a line scan, not a YAML parser, that catches unpinned refs as workflows are written, not YAML written to evade it. Neither claims any longer that every `uses:` is checked. Comments only. (`orca-lc test-lock on`, reason in commit body citing the round-5 local review, `test-lock off`.)
- [x] 7.2 `tests/workflows.test.sh`: pure refactor, no behaviour change. The document-start rule (`---` at the line's start, then whitespace) is written once as a named regex and used by both `node_start` (:61) and `flow_open` (:24). `props` is built from `vtag` instead of repeating `!<[^>]*>` (:14-15); `vtag` drops its `^`, which moves to its one use (:87). The bad and good fixtures, their cases and the failure count (32) stay as they are. (`orca-lc test-lock on`, reason in commit body, `test-lock off`.)
- [x] 7.3 `orca-lc test-affected` passes `tests/workflows.test.sh`, then `orca-lc gate` passes. (Passed on 2026-12-15: `orca-lc test-affected` ran `tests/workflows.test.sh`, and `orca-lc gate` passed 31/31 test files.)
