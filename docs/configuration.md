# Configuration reference

Orca reads one file per repository: `.orca/config.json` in the main checkout, shared by every worktree through its `.orca` link and never committed. Its `.gitignore` line is `.orca`, with no trailing slash: `.orca/` matches directories only and misses the `.orca` link in each worktree.

`orca-lc init` writes the file, proposing each value from the repository, and a rerun edits it (see [Getting started](getting-started.md#adopt-a-repository)). [`orca.example.json`](../orca.example.json) is a full example; its values are samples for a TypeScript project, not defaults. `orca-lc config <key>` prints one key as Orca reads it.

## Keys

Default is what Orca does when the key is absent or empty. Where `orca-lc init` writes something else, the Default column says so.

| Key | Type | Default | Example | What |
|---|---|---|---|---|
| `project` | string | none; session names fall back to `proj` (init: the repository's directory name) | `"myproj"` | Short project name, used in session names when no ticket applies |
| `sharedDir` | string | the repository's `.orca`, which in a worktree is the link to the main checkout's (init: `<main checkout>/.orca`) | `"/abs/path/to/main-checkout/.orca"` | Absolute path to the main checkout's `.orca`, holding the state every worktree shares |
| `baseBranch` | string | `main` (init: origin's default branch) | `"main"` | Branch new worktrees start from, and that `test-affected`, `evidence` and `stack` measure against |
| `gate` | string | none; `orca-lc gate` refuses (init: detected from the repository) | `"npm run lint && npm run typecheck && npm test"` | Command that must pass before a push |
| `leakCheck` | boolean | off | `true` | Scan for denylisted terms in the gate, in shared writes and in queued inbox messages; see [leakCheck](#leakcheck) |
| `gateTimeoutMin` | number | `30` | `30` | Minutes before a hung gate is stopped with `ORCA_GATE_TIMEOUT` (exit 124); fractions allowed, `0` or less sets no limit, enforced only with `timeout` or `gtimeout` on `PATH` |
| `testCommand` | string | none; `test-affected` refuses (init: vitest, jest or pytest when detected) | `"npx vitest run"` | Test runner `orca-lc test-affected` calls with the affected test files appended |
| `testGlob` | string (regex) | none; no file is test-locked (init: per language detected) | `"\\.test\\.tsx?$"` | Test file paths the test lock guards; see [testGlob](#testglob) |
| `sourceGlob` | string (regex) | none; no search advice (init: per language detected) | `"src/\|\\.tsx?\\b"` | Source paths; a Bash search or read over them is pointed at the code graph |
| `toolAdvice` | boolean | `true` | `true` | Point Bash reads, searches and writes at the dedicated tools, once per session per kind; only a JSON `false` turns it off |
| `ticketPattern` | string (regex) | `[A-Z]+-[0-9]+` (init: the most common ticket prefix in branch names) | `"ABC-[0-9]+"` | Ticket ids in worktree paths and branch names |
| `tracker` | string | none; sessions ask the user where tickets live (init: GitHub Issues, or a Jira or Linear MCP server, when detected) | `"GitHub Issues on owner/repo"` | Where tickets live, in words a session can act on |
| `roles` | object | none; a tab labelled with one of the four role names (`orchestrator`, `propose`, `apply`, `review`; case and a ticket prefix ignored) takes that role, any other is `session` (init: the four roles mapped to themselves) | `{"Orchestrator": "orchestrator", "Propose": "propose", "Apply": "apply", "Review": "review"}` | Map of herdr tab labels to role names |
| `reviewPasses` | array of [check entries](#check-entries) | none; only the three default passes run (init: `["security-review"]`) | `["security-review"]` | Review passes run in addition to the default passes `orca-complexity`, `orca-spec` and `orca-standards`; naming a default pass does not run it twice |
| `applyChecks` | array of [check entries](#check-entries) | none | `[]` | Checks the apply session runs before the gate |
| `reviewChecks` | array of [check entries](#check-entries) | none | `[{"do": "Open each changed screen and check it renders", "when": "\\.tsx$"}]` | Checks the review session runs on its own stack |
| `standardsFile` | string | none; the `orca-standards` pass is skipped | `"docs/standards.md"` | Path, relative to the repository root, of the coding standards `orca-standards` reads |
| `reviewExcludes` | string (regex) | none | `"\\.lock$\|^dist/"` | Paths left out of every review pass and check; see [reviewExcludes](#reviewexcludes) |
| `skipDefaultPasses` | array of strings | none; all three default passes run | `["orca-standards"]` | Default passes not run; see [skipDefaultPasses](#skipdefaultpasses) |
| `envFiles` | array of strings | none (init: `[".env"]`) | `[".env"]` | Env files copied from the main checkout into each new worktree. Literal paths relative to the repository root; no patterns |
| `linkPaths` | array of strings | none | `[".envrc"]` | Untracked paths each worktree links back to the main checkout. Literal paths relative to the repository root; no patterns |
| `claude.mcp` | object | none; every session gets Claude Code's usual MCP servers (init: `{}`) | see [claude.mcp](#claudemcp) | Per role, the only MCP servers a session started by `role start` loads |
| `envCommand` | string | none | `"./scripts/stack-env.sh"` | Command printing the worktree stack's env vars (`KEY=value` lines), loaded before the gate runs |
| `ports` | array of strings | none | `["web", "db"]` | Port names a ticket's stack needs; each becomes `<NAME>_PORT` in the worktree's `.env.local` |
| `portScheme` | object | `{"base": 3000, "slots": 100, "step": 10}` | `{"base": 3000, "slots": 100, "step": 10}` | Port = base + (ticket number mod slots) × step + position in `ports`; a ticket id with no trailing number uses `cksum` of the uppercased id |
| `stackUp` | string | none; `worktree up --stack` refuses (init: `scripts/stack-up.sh` when present) | `"./scripts/stack-up.sh"` | Command that starts a worktree's stack, run with `ORCA_TICKET` (lowercase ticket id), `ORCA_WORKTREE` and the ports exported; examples in [`examples/stack/`](../examples/stack/) |
| `stackDown` | string | none (init: `scripts/stack-down.sh` when present) | `"./scripts/stack-down.sh"` | Command that stops a worktree's stack, run by `worktree down` with the same variables |
| `migrateCommand` | string | none; `worktree up --stack` notes the stack's data may be behind | `"npm run db:migrate"` | Command run after `stackUp`, with the same variables exported |
| `prShareLimit` | number | none; no size counting, changes share a PR only when the proposal groups them (init: `1500`) | `1500` | Combined counted size under which small changes may share one PR |
| `stackTool` | string | `auto` | `"auto"` | What `orca-lc stack` drives: `gh-stack` ([github/gh-stack](https://github.com/github/gh-stack)), `git` (plain git + `gh pr`), or `auto` (gh-stack when installed) |
| `discoveriesDir` | string | `discoveries` | `"discoveries"` | Directory under `sharedDir` holding discoveries |
| `handoffArchiveDays` | number | `7` | `7` | Days `orca-lc tidy` keeps archived handoffs and inbox messages before deleting them |
| `minFreeMemMb` | number | `3000` | `3000` | Available memory, in MB, under which `role start` refuses to open a new session; reuse, `--replace` and systems without `/proc/meminfo` (macOS) skip the check |
| `roleStartTimeoutMs` | number | `60000` | `60000` | How long, in ms, `role start` lets herdr wait for a new session to reach its prompt; capped at herdr's `300000` |

## claude.mcp

An object keyed by role (`propose`, `apply`, `review`, or an extra session's name). Each entry is that role's whole MCP server set in Claude Code's `--mcp-config` format:

```json
"claude": { "mcp": {
  "propose": { "mcpServers": {} },
  "review": { "mcpServers": { "playwright": { "command": "npx", "args": ["@playwright/mcp@0.0.84"] } } }
} }
```

- A session `role start` opens for a role with an entry starts with `--strict-mcp-config`: it loads only these servers, plus Claude Code's built-in integrations such as `claude-in-chrome`, which strict mode does not drop. An empty `mcpServers` leaves only those built-ins. Strict mode also drops claude.ai connectors (Gmail, Drive and the like) from that session.
- `role start` reads the entry only when it opens a new session, and checks only the started role's entry, so a malformed entry for another role does not stop it. A session `role start` reuses keeps the set it started with.
- A role with no entry, and a session opened by hand, get Claude Code's usual set.
- The JSON goes on the `claude` command line, visible in the process list: keep secrets out of a server's `env`.

## leakCheck

With `leakCheck: true`:

- the gate also runs `orca-lc leak-check` over the commits no remote has, and a hit fails it, leaving no marker;
- `discover`, `role start` and `inbox send` refuse text that carries a denylisted term before writing it;
- pretool blocks a Write or Edit into the shared `handoffs/` or discoveries directory on a hit, and blocks any such write it could not scan (an `orca-lc` on `PATH` too old to have `leak-check --stdin`: re-run `install.sh`).

The denylists are `~/.config/orca/denylist` and `.orca/denylist`, both untracked. A denylist that exists but cannot be read makes the second and third refuse with exit 2, and fails the gate (`ORCA_GATE_FAIL`, exit 1).

## reviewExcludes

A regex of paths removed from what every review pass and `reviewChecks` entry reads, and from what the `when` patterns of `reviewPasses` and `reviewChecks` match. `applyChecks`, the gate and `orca-verifier` still see the whole diff; the verifier only drops excluded paths from its unasked-change findings.

## skipDefaultPasses

An array naming default passes (`orca-complexity`, `orca-spec`, `orca-standards`) not to run. Each stays in the findings file's passes table as `skipped: off in skipDefaultPasses`, also when `reviewPasses` names it. A name that is not a default pass is ignored and noted in the findings file header.

## testGlob

A regex matched against the absolute physical path of the file a Write or Edit targets (links resolved), so anchor it to a directory, not to the repository root: `[/\\]tests[/\\]` matches, `^tests/` never does. A match is blocked unless `orca-lc test-lock on` is set in the worktree holding the file. `[/\\]` matches Windows separators too.

## Check entries

`reviewPasses`, `applyChecks` and `reviewChecks` take the same entries:

- A skill name (any name with a colon, or one that matches no agent type): the skill is invoked, with any words after the name as its arguments. Example: `"security-review"`.
- An agent name: that agent is dispatched. Example: `"orca-complexity"`.
- `{"do": "<instruction>"}`: the session carries out the instruction as written.
- Any object entry may add `"when": "<regex>"` to run only when a path matches: a review path (the diff's paths minus `reviewExcludes`) for `reviewPasses` and `reviewChecks`, any path in the diff for `applyChecks`.

An `orca-apply` or `orca-review` subagent cannot dispatch agents: it reports an agent entry as `skipped: needs an agent`, and the orchestrator dispatches it.
