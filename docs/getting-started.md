# Getting started

From nothing to a first ticket: prerequisites, install, adopting a repository, and the first run. Only Linux is verified so far; the README's Install section covers macOS and Git Bash as well.

## Prerequisites

| Tool | Tier | Enables | Install |
|---|---|---|---|
| Claude Code 2.1.318 or later | required | the sessions themselves | [docs.claude.com](https://docs.claude.com/en/docs/claude-code/setup) |
| git | required | worktrees, branches, the gate marker | [git-scm.com](https://git-scm.com/downloads) |
| bash | required | `orca-lc`, the hooks, `install.sh` | your distribution's package |
| jq | required | reading the config and the hook input | [jqlang.org](https://jqlang.org/download/) |
| gh | required | PRs, `worktree down`'s merged-PR check | [cli.github.com](https://cli.github.com) |
| herdr | required | the session board: tabs, peers, messages | [herdr.dev](https://herdr.dev/tui) |
| codegraph | recommended | affected tests for `orca-lc test-affected` and `evidence` | [github.com/colbymchenry/codegraph](https://github.com/colbymchenry/codegraph) |
| codebase-memory-mcp | recommended | blast radius for `orca-lc evidence` | [github.com/DeusData/codebase-memory-mcp](https://github.com/DeusData/codebase-memory-mcp) |
| direnv | recommended | a per-repository GitHub account | [direnv.net](https://direnv.net/docs/installation.html) |
| openspec | recommended | the CLI the propose role writes change proposals with | [github.com/Fission-AI/OpenSpec](https://github.com/Fission-AI/OpenSpec) |
| mattpocock-skills plugin | recommended | a fallback for Orca's own `grilling` skill only | [github.com/mattpocock/skills](https://github.com/mattpocock/skills) |
| util-linux `flock` | optional | locking handoff writes; without it `orca-lc` falls back to a mkdir lock. The two locks do not exclude each other, so use one `sharedDir` from one kind of host | your distribution's package |
| `playwright-mcp` on `PATH` | optional | browser tools for `orca-apply` and `orca-review` | `npm i -g @playwright/mcp` |

herdr learns each Claude session's id from a hook its Claude Code integration adds; `orca-lc role start` needs that id. Install the integration once, after herdr:

```bash
herdr integration install claude
```

`herdr integration status` shows `claude: current` once it is in place.

`install.sh` checks every required tool before it changes anything and stops naming each missing one. It offers the recommended tools it has a command for after Orca is installed, and lists the others with their link.

## Install

```bash
git clone -b stable https://github.com/Umbra-Productions-Development/Orca.git
cd Orca && ./install.sh
```

`stable` is the release branch; `main` is where Orca is developed. `install.sh` links `orca-lc` into `~/.local/bin` and the hooks, skills and agents into the Claude config dir (`$CLAUDE_CONFIG_DIR`, else `~/.claude`). Its flags, updating and uninstalling are in the [README's Install section](../README.md#install).

Open a new shell afterwards and check that `orca-lc help` runs. If it is not found, add `~/.local/bin` to `PATH`.

## Adopt a repository

### With `orca-lc init`

In the repository's main checkout:

```bash
orca-lc init
```

`init` proposes a value for `project`, `baseBranch`, `ticketPattern`, `tracker`, `testCommand`, `gate`, `stackUp` and `stackDown`, each detected from the repository, and an empty list for `ports`, one prompt at a time: Enter accepts the proposal, typed input replaces it (for `ports`, port names separated by spaces or commas), and `-` leaves it empty. It then shows the whole config and asks `Write <file>? [y/N]`. Every other key gets a default that works in any project. It also adds a `.orca` line to `.gitignore`; commit that line.

- `orca-lc init --yes` accepts every proposal without asking. Without a terminal, `init` refuses unless `--yes` is given.
- Run `orca-lc init` again to edit the config: each key already set is proposed with its current value.

Check at least `gate` (the command that must pass before a push), `ticketPattern` and `baseBranch`. Every key is described in the [configuration reference](configuration.md).

### By hand

1. Copy [`orca.example.json`](../orca.example.json) to `.orca/config.json` in the main checkout.
2. Replace its values: they are samples for a TypeScript project, not defaults. Set at least `gate`, `ticketPattern`, `baseBranch`, and `sharedDir` (the absolute path of that `.orca` directory). Remove the keys you do not use; the [configuration reference](configuration.md) gives each key's default.
3. Add a `.orca` line to `.gitignore`, with no trailing slash, and commit it.

### A stack per ticket

When each ticket needs its own running stack (app server, database), set `ports`, `stackUp` and `stackDown`. [`examples/stack/`](../examples/stack/) has docker compose scripts to copy. A per-worktree stack (`orca-lc worktree up <ticket> --stack`) runs whatever `stackUp` names, so it needs only what that command needs.

## First ticket

Everything runs inside herdr. The short version; [Using Orca day to day](daily-use.md) walks through each step.

1. Open a herdr tab labelled `orchestrator` in the repository's main checkout, start Claude Code there, and give it the ticket. The SessionStart hook prints the session's context and points it at the `orca` skill.
2. The orchestrator runs `orca-lc worktree up <ticket>` (add `--stack` to start the ticket's stack): a branch and worktree for the ticket, with a herdr workspace of its own.
3. It starts propose in a tab of that workspace: `orca-lc role start <ticket> propose`, with the scope on stdin. Propose explores, grills you on the open decisions, commits the proposal and reports back.
4. It dispatches apply, then review, as background subagents of its own session (`orca-apply`, `orca-review`), each with a handoff from `orca-lc handoff write <ticket> apply|review`. Apply implements the tasks and runs the gate; review reports findings, apply fixes them. `orca-lc role start <ticket> apply|review` drives a role by hand in its own tab instead.
5. When you ask for it, the orchestrator pushes, behind the gate: `git push` is refused unless `orca-lc gate` passed on that exact tree. PRs merge on GitHub; `git merge` is always refused.
6. After the PR merges: `orca-lc worktree down <ticket>`.

When something refuses or blocks, see [Troubleshooting](troubleshooting.md).
