## Context

- The findings file is `<gitdir>/orca-findings.md`, laid out per the skill's "Reconcile": a `# Review — <branch> @ <sha> vs <base>` header, an optional `skipDefaultPasses:` line, a `## Passes` table, then `## Findings` with `### Blocker`, `### Should fix` and `### Suggestion`, each holding `none` or lines of the form ``- `path:line[-line]` — claim — evidence — sources: a, b``. A finding with no single location reads `` `—` `` in place of `path:line`.
- `ghx` (bin/orca-lc) runs `gh` under the repo's direnv, so a direnv token is used; every gh call here goes through it.
- GitHub's create-review endpoint (`POST repos/{owner}/{repo}/pulls/{n}/reviews`) takes `commit_id`, `body`, `event` and `comments[]` (`path`, `line`, `side`, optional `start_line`/`start_side`, `body`) and creates the review and all its comments in one call. A comment on a line outside the diff fails the whole call with 422, as does `event: APPROVE` on the caller's own PR.
- `tests/stub/gh` records every call in `$GH_STUB/calls` and answers from files under `$GH_STUB`.

## Command

`orca-lc review publish <ticket> [--yes]`. `review` with any other subcommand, or none, prints usage (exit 2). `cmd_review_queue` and the `review-queue` command stay as they are.

### Steps

Every step runs with or without `--yes`; the first failure dies (exit 1) with the message given, and nothing is posted.

1. **Worktree.** List `git worktree list --porcelain`; keep the worktrees whose branch yields the ticket through `ticket` (the `ticketPattern` match, lower-cased by `tkey`) and equals `tkey <ticket>`. Exactly one: use it. None: when the current worktree's `ticket` matches, use it; otherwise die `no worktree for <ticket>`. Several: die naming each path.
2. **Findings.** Read `$(git -C <wt> rev-parse --git-dir)/orca-findings.md`; missing: die `no findings file: <path>`. Parse the header into branch, sha and base; a header that does not parse dies naming the file. Parse the passes table (kept verbatim for the body) and the three tiers.
3. **PR.** `ghx pr list --head <branch> --state open --json number,headRefOid,author,url`. None: die `no open PR for <branch>`.
4. **Fresh.** The findings sha (expanded with `git rev-parse` in the worktree) must equal `headRefOid`; otherwise die `reviewed <short> but PR head is <short>; re-review first`.
5. **Own PR.** `ghx api user -q .login`; equal to the PR author's login: die `PR #<n> is yours; the review stays in <findings path>`.
6. **Once.** `ghx api repos/{owner}/{repo}/pulls/<n>/reviews --paginate`; any review whose `user.login` is the gh user and `commit_id` is the reviewed sha: die `already published at <short>: <review url>`.
7. **Placement** (below), from the diff `git -C <wt> diff -U0 <merge-base of base and sha>..<sha>`; `base` (a leading `origin/` dropped) resolves to `origin/<base>` after fetching it, else the local branch, as `pick_base` does.
8. **Preview or post.** Print the preview (below). Without `--yes`, end with `preview only; rerun with --yes once the user approves` and exit 0. With `--yes`, write the payload to a temp file and run `ghx api --method POST repos/{owner}/{repo}/pulls/<n>/reviews --input <file>`; print the review's `html_url` on success; on failure print gh's error and exit 1.

`{owner}/{repo}` is gh's own placeholder, filled from the worktree's repo.

### Placement

The diff's `@@ -a,b +c,d @@` hunks give, per path, the new-side line ranges `c..c+d-1` (`d` absent means 1; `d` 0 means no lines). For each finding:

- `` `—` ``, or a path not in the diff: **body**.
- `path:L`: **inline** at `line: L, side: RIGHT` when `L` is in a hunk of that path; else **body**.
- `path:L1-L2`: **inline multi-line** (`start_line: L1, start_side: RIGHT, line: L2, side: RIGHT`) when both are in the same hunk; else **inline** at `L2` when `L2` is in a hunk; else **body**.

A reversed range (`L1` > `L2`) is read as `L2-L1`. A path git prints with a trailing TAB (one holding a space) or C-quoted is read back unquoted, as the leak parser reads it.

### Review content

- `event`: `APPROVE` when Blocker and Should fix are both `none`, else `COMMENT`.
- `commit_id`: the reviewed sha.
- Inline comment `body`:
  ```
  **<Tier>** — <claim>

  <evidence>

  Sources: <sources>
  ```
  `<Tier>` is `Blocker`, `Should fix` or `Suggestion`.
- Review `body`:
  ```
  Reviewed at `<sha>` against `<base>`: <APPROVE|COMMENT>

  <the passes table, verbatim>

  ### Findings outside the diff
  - **<Tier>** — `<location>` — <claim> — <evidence> — sources: <sources>
  ```
  The last section is left out when no finding is placed in the body. Body findings run in tier order, Blocker first.

### Preview

Printed for both modes before anything is posted:

```
PR #<n> <url>
event: <APPROVE|COMMENT>
--- body
<body>
--- comments (<k>)
<path>:<line> [<Tier>] <claim>
...
```

A multi-line comment prints as `<path>:<start-line>-<line>`.

## Tests

New file `tests/review-publish.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). `tests/stub/gh` gains (also a test edit):

- `pr list` returning `headRefOid`, `author` and `url` from `prs.json` when the test sets them;
- `api user` answering `-q .login` from `$GH_STUB/user`;
- `api repos/{owner}/{repo}/pulls/<n>/reviews` GET answering from `$GH_STUB/reviews.json` (default `[]`), and `--method POST … --input <f>` copying `<f>` to `$GH_STUB/posted.json` and answering `{"html_url": "https://example.test/review/1"}`. `$GH_STUB/post-fails` makes the POST exit 1 with a 422 message.

Fixture: `new_repo` with `"ticketPattern":"T-[0-9]+"`; branch `t-1/work` with a commit changing `a.sh` lines 3–5 of a 10-line file; `prs.json` holds an open PR for `t-1/work` with `headRefOid` at that commit and an author other than `$GH_STUB/user`; a findings file written into the repo's gitdir, headed with that sha and `main`.

1. **Preview**: findings with one Should fix at `a.sh:4`. `review publish T-1` exits 0, prints `event: COMMENT`, the comment line and `preview only`, and `calls` has no POST.
2. **Post**: case 1 with `--yes`. `posted.json` has `commit_id` = the sha, `event` `COMMENT`, one comment at `a.sh`, `line` 4, `side` `RIGHT`, body starting `**Should fix** — `; the review body starts ``Reviewed at `<sha>` against `main`: COMMENT`` and holds the passes table.
3. **APPROVE**: only Suggestions. `event` is `APPROVE`.
4. **Placement**: findings at `a.sh:4-5` (one hunk), `a.sh:2-4` (start outside, end inside), `a.sh:9` (outside the diff), `README:1` (path not in diff) and `` `—` ``. Posted: a multi-line comment `start_line` 4 / `line` 5, a single comment at 4, and the other three in the body under `### Findings outside the diff`, Blocker first.
5. **Stale**: `headRefOid` differs from the findings sha. Exit 1, message has `re-review first`, no POST.
6. **Own PR**: PR author equals `$GH_STUB/user`. Exit 1, message names the findings path, no POST — with and without `--yes`.
7. **Once**: `reviews.json` holds a review by the user at the sha. Exit 1, message has `already published`, no POST.
8. **No PR / no findings / no worktree**: each exits 1 with its message.
9. **Worktree lookup**: run from the main checkout while the ticket's worktree is a linked worktree made with `git worktree add`; the findings file is read from that worktree's gitdir.
10. **POST fails**: `post-fails` set; exit 1 and gh's message is printed.
11. **Usage**: `orca-lc review` and `orca-lc review foo` exit 2; `orca-lc review-queue` still dispatches to `cmd_review_queue`.
12. **Several worktrees**: a second worktree on a branch carrying the ticket. Exit 1, both paths named, no POST.

Round-2 review fixes added cases alongside these: every tier `none` (APPROVE, no comments), evidence holding ` — `, and a local `main` behind `origin/main`.

Round-4 review fixes added cases 13–15: a diff whose hunk list passes the 128 KiB argument cap (posted, no temp file left after a success or a failed post), a path with a space and a UTF-8 path (both inline), and a reversed range (`start_line` 3, `line` 5).

## Decisions

- Without a flag `review publish` prints a preview; `--yes` posts, and the skill says to pass it only after the user approves in the turn — user (Q1, recommended, accepted).
- The worktree is found from the ticket's branch via `git worktree list`, else the current worktree when its ticket matches; none or several dies naming them — user (Q2, recommended, accepted).
- The PR is the open PR whose head is the ticket branch; a findings sha that is not the PR's head sha refuses with "re-review first"; the review is pinned to the reviewed sha with `commit_id` — user (Q3, recommended, accepted).
- Findings outside the diff hunks, or at `—`, go into the review body under "Findings outside the diff", tier-opened; a range inside one hunk is a multi-line comment, else anchored at its last line when that is in the diff, else the body — user (Q4, recommended, accepted).
- A PR authored by the gh user is refused and the review stays local; no override flag — user (Q5, recommended, accepted).
- A review by the gh user already on the PR at the reviewed sha refuses a second publish — user (Q6, recommended, accepted).
- Inline comment: `**<Tier>** — <claim>`, evidence, `Sources:`; body: the reviewed-at line with the verdict, the passes table verbatim, then the outside-diff section; APPROVE only when Blocker and Should fix are both `none` — user (Q7, recommended, accepted).
- One change, `orca-23-review-publish`, one PR, with a spec delta; `review publish` is a subcommand and `review-queue` stays — user (Q8, recommended, accepted).
- The preview runs every check the post runs, so it refuses exactly where `--yes` would; the whole review goes out in one `POST …/reviews` call, all or nothing — propose, read back and confirmed by the user.

## Risks

- `gh api --paginate` on a PR with many reviews costs several calls; one per publish is acceptable.
- Placement trusts the local diff from the merge base to the reviewed sha to match GitHub's PR diff. That holds when the PR's base is `base` and the head is the reviewed sha (step 4). A PR retargeted to another base after the review could still give a 422, which is reported and nothing is posted.
- The findings parser follows the layout #3 defined. A hand-edited file that breaks it fails at step 2, before anything is posted.
