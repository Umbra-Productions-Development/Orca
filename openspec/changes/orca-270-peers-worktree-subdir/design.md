## Matching

`agents_json` keeps `repo_wts` (the `worktree` paths of `git worktree list --porcelain`, as a JSON array) as its input. For each herdr agent, the jq filter computes the matching root:

- a root `r` matches cwd `c` when `c == r` or `c` starts with `r + "/"`;
- among matching roots, the longest one is kept (`max_by(length)`), so a session in a worktree nested under the main checkout (for example `<main>/.claude/worktrees/x`) belongs to that worktree, not to the main checkout;
- an agent with no matching root, or with no `cwd`, is dropped, as today.

Paths are compared as strings, as today: no `realpath` and no trailing-slash trimming. Herdr and `git worktree list` both report absolute paths without a trailing slash.

## Output

The record keeps its fields. Only `dir` changes: it is the basename of the matched root (`$root | split("/") | last`) instead of the basename of the cwd. `cwd` stays the agent's real cwd, so `notify`'s `sent to … <cwd>` line still shows where the session runs.

These callers read `dir` and now see the worktree name for a subdirectory session:

- `cmd_peers`: the `dir` column;
- `resolve_target`: the ticket match `(.dir|ascii_downcase)==$t`, and the "matches several sessions" list;
- `cmd_notify`'s blocked-peer message.

For a session at a worktree root, `dir` is the same as before.

## Tests

New file `tests/peers.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`). Fixture: a main checkout `$tmp/main` with `.orca/config.json` (`ticketPattern` `ABC-[0-9]+`), worktrees `$tmp/ABC-1` and `$tmp/ABC-10` (a sibling whose path has `ABC-1` as a string prefix), and a worktree `$tmp/main/nested/ABC-2` inside the main checkout. A fake `herdr` first on `PATH` answers `agent list` from a JSON file and logs `agent prompt` calls. `HERDR_ENV=1`.

Agents:

| name | status | cwd | sid |
|---|---|---|---|
| abc1-orchestrator | idle | `$tmp/ABC-1` | sidroot |
| abc1-propose | idle | `$tmp/ABC-1/docs` | sidsub |
| abc10-apply | idle | `$tmp/ABC-10` | sidten |
| abc10-propose | blocked | `$tmp/ABC-10/docs` | sidblock |
| abc2-review | idle | `$tmp/main/nested/ABC-2/src` | sidnest |
| other | idle | `$tmp/ABC-1x` (not a worktree) | sidother |

1. **peers lists subdirectory sessions**: `orca-lc peers` lists `abc1-propose` with dir `ABC-1`, and `abc1-orchestrator`.
2. **directory boundary**: `abc10-apply` is listed with dir `ABC-10`, never `ABC-1`; `other` is not listed.
3. **nested worktree**: `abc2-review` is listed with dir `ABC-2`, not `main`.
4. **notify by ticket and role**: `orca-lc notify ABC-1 --role propose "x"` exits 0, prompts `abc1-propose`, and its `sent to` line shows the cwd `$tmp/ABC-1/docs`.
5. **notify by session-id prefix**: `orca-lc notify sidsub "x"` exits 0, prompts `abc1-propose`, and its `sent to` line shows the subdirectory cwd.
6. **notify by name**: `orca-lc notify abc1-propose "x"` exits 0 and prompts `abc1-propose`.
7. **notify by pane id**: `orca-lc notify p2 "x"` exits 0 and prompts `abc1-propose`.
8. **notify by ticket, several sessions**: `orca-lc notify ABC-1 "x"` with no owner recorded exits 2 and lists both `abc1-` sessions, not `abc10-apply`.
9. **role owner**: `orca-lc role owner ABC-1 --set propose` exits 0 and names `abc1-propose`.
10. **context**: `orca-lc context`'s peers section lists `abc1-propose` with dir `ABC-1` and `abc2-review` with dir `ABC-2`.
11. **notify by ticket, owner recorded**: after case 9, `orca-lc notify ABC-1 "x"` exits 0 and prompts `abc1-propose`.
12. **blocked peer**: `orca-lc notify ABC-10 --role propose "x"` exits 1, prompts nobody, and names `abc10-propose ABC-10`.

Cases 1 and 3 to 8 fail before the fix and pass after it: before it, a subdirectory session is dropped, so cases 4 to 7 find no live session for `abc1-propose`, and case 8 finds only `abc1-orchestrator` and sends to it. Case 2 guards the boundary. Cases 9 to 12 cover the other callers of `dir` and `resolve_target`. Cases 6 and 7 come from the PR #289 review (name and pane id are targets the proposal names as unreachable, so each gets a case).

## Decisions

- A session is a peer when its cwd equals a worktree root or lies under one on a `/` boundary. Decided by: user (delegated: recommended option).
- When several worktree roots match, the longest wins. Decided by: user (delegated: recommended option).
- `dir` is the matched worktree root's basename, and `cwd` stays the real cwd, so ticket targeting and the `peers` column work for subdirectory sessions. Decided by: user (delegated: recommended option).
- Paths are compared as strings, with no `realpath` or trailing-slash normalization. Decided by: user (delegated: recommended option).
- #257 (pane-id notify across repos) stays out of this change. Decided by: user (delegated: recommended option).
- Tests go in one new `tests/peers.test.sh` with a fake herdr, covering the cases in "Tests". Decided by: user (delegated: recommended option).
- A git repo cloned inside a worktree, but not one of this repo's worktrees, has its sessions claimed by the enclosing worktree; accepted and stated in Risks, no per-session repo check. Decided by: propose (PR #289 review, design.md Risks thread).
- One line each in `docs/daily-use.md` and `skills/orca/SKILL.md`; no spec delta, since `openspec/specs` has no baseline yet (#62). Decided by: user (delegated: recommended option).

## Risks

- A main checkout that holds non-worktree directories now claims sessions in them (for example `<main>/docs`). That is the intended behaviour: they run in this repo.
- A separate git repo cloned inside a worktree (for example `<main>/other-repo`) is not one of this repo's worktrees, yet its sessions are claimed too: `peers` lists them with the enclosing worktree as `dir`, and `notify` reaches them by name, pane id or session id, and by the enclosing worktree's ticket (as one more session of that ticket, so with several sessions it goes to the owner or lists them). Accepted: telling them apart takes a `git rev-parse --show-toplevel` per session on every `peers`, `notify` and `context`, for a layout that is rare; the cost of a miss is a peer listed that belongs to another repo, and a message sent to it only when it is named on purpose. Cross-repo targeting stays with #257.
