# Orca

Orchestrated agent lifecycle for [Claude Code](https://claude.com/claude-code). CLI: `orca-lc`.

Orca runs one ticket as a small team of Claude Code sessions, each with one role, each in the ticket's own git worktree. A shell CLI (`orca-lc`), a set of hooks, six agents and three skills hold the sessions to the same rules: a gate before every push, one owner of the tree at a time, written handoffs between roles, and evidence attached to every review.

It knows nothing about any particular project. Everything project-specific lives in one untracked file per repository: `.orca/config.json`.

## Roles

A ticket gets one terminal tab per session, managed through herdr.

| Role | Owns | Never |
|---|---|---|
| Orchestrator | The user's entry point. Environment, starting sessions, routing findings, PRs | Explores, writes specs or code, reviews |
| Propose | Exploration, grilling, the proposal artifacts | Writes code, reviews its own proposal |
| Apply | Implementing the committed proposal, the gate, fixes for review findings | Changes what the proposal means |
| Review | Reviewing the proposal and the code, the verifier, reconcile and the tiered findings file | Fixes what it finds |

Ownership moves forward only: propose, then apply, then review until merge. Only the owner edits the tree.

`orca-lc role start <ticket> <role> [--as <name>] [--replace <name>] [--new] < body` opens a role's session, writes its handoff and sends the first prompt, each once: rerunning it with the same body finishes what is missing or prints `already sent: <handoff>`. It refuses when the role's live session already received a handoff; `--new` clears an idle one and gives it the new handoff. `--as <name>` writes the handoff as that session, taking over another one's unread handoff; `--replace <name>` exits a live extra session before starting a new one. A session stuck at a startup prompt is reported with herdr's error, the tab, the pane and its last lines.

`orca-lc role retire <ticket> <role> [--wait]` exits a role's session and keeps its tab, so the next `role start` for that role runs in the same tab and `claude --resume` there lists the earlier sessions. It refuses a working session, or one herdr shows as `unknown`, unless `--wait` is given, which waits up to an hour for it to go idle first. It refuses a session blocked at a prompt, since `/exit` and Enter typed there could answer the prompt.

## What it enforces

- **Gate:** `orca-lc gate` runs the project's gate command and marks the exact tree, and skips when that tree already passed (`--force` reruns it). `git push` is refused without a fresh marker; `git merge` is always refused.
- **Waiting:** a `sleep` before reading a background task's output, checking a peer, or polling CI is refused; ending the turn gets the result sooner.
- **Test lock:** edits to test files are blocked unless `orca-lc test-lock on` is set in the worktree that holds the file, whatever the session's cwd. The Stop hook flags a lock left on in the session's own worktree, and one the session left on in another worktree.
- **Handoffs:** `orca-lc handoff write` creates a handoff that already carries the receiving role's rules. A handoff read once is archived, never over another. A ticket and role hold one live handoff at a time.
- **Evidence:** `orca-lc evidence` writes the diff's blast radius and affected tests to one file that every review pass and the verifier read.
- **Stacked PRs:** `orca-lc stack add|list|rebase|prs` keeps one branch per change in the worktree and opens their PRs on each other. `prs` runs only from the top of the stack, behind the same gate, and `rebase` carries the stack over a squash merge. It drives gh-stack or plain git + `gh pr`, as `stackTool` says.
- **Leak check:** `orca-lc leak-check [range]` scans commits no remote has yet (or the given range) for terms from the untracked denylists `~/.config/orca/denylist` and `.orca/denylist`, and names each hit by location and denylist line. `--file <path>...` scans each path and its lines, reporting `file path:1` and `file:<line>` so the path is never echoed; `--stdin <label>` scans stdin lines as `<label>:<line>`. With `leakCheck: true` the gate runs it, so a hit leaves no marker and the push is refused; `discover`, `role start` and `inbox send` refuse text that carries a term before writing it; and a Write or Edit into the shared `handoffs/` or discoveries directory is blocked on a hit in its file name or content. A denylist that exists but cannot be read makes each of these refuse with exit 2, naming it `global` or `project`, never by path. pretool blocks a handoff or discovery write whenever the scan fails, not only on a hit: that includes an `orca-lc` on `PATH` too old to have `leak-check --stdin`, which blocks every such write until `install.sh` is re-run from the current checkout. To cover pushes from a terminal too, add the one-line hook: `printf '#!/bin/sh\nexec orca-lc leak-check --pre-push\n' > .git/hooks/pre-push && chmod +x .git/hooks/pre-push`.
- **Discoveries:** `/discover` records a rule learned on one ticket so later sessions don't relearn it.

`orca-lc help` lists every command.

## Agents

| Agent | What |
|---|---|
| `orca-apply` | The apply role as a background subagent of the orchestrator: works its handoff, commits task by task, runs `applyChecks` and the gate, reports |
| `orca-review` | The review role as a background subagent of the orchestrator: evidence, skill passes and checks, then reconciles the agent passes and the verifier that the orchestrator dispatches into the findings report. Never edits code |
| `orca-verifier` | Clean-context pass before a task is reported done: runs the gate, reads the diff against `tasks.md` |
| `orca-complexity` | Default review pass: needless complexity in the diff |
| `orca-spec` | Default review pass: the diff against the openspec change, or the ticket's acceptance criteria |
| `orca-standards` | Default review pass: the diff against `standardsFile` |

The orchestrator dispatches `orca-apply` and `orca-review` by default, one at a time per worktree (Claude Code only). `orca-lc role start` still opens a role in its own tab to drive it by hand.

[docs/daily-use.md](docs/daily-use.md) walks one ticket through the whole lifecycle.

## Requirements

Required: Claude Code 2.1.318 or later, git, bash, jq, gh and herdr. Only Linux is verified so far. The recommended and optional tools, and what each enables, are in [Getting started](docs/getting-started.md#prerequisites).

## Install

```bash
git clone -b stable https://github.com/Umbra-Productions-Development/Orca.git
cd Orca && ./install.sh
```

`install.sh` links `orca-lc` into `~/.local/bin`, links the hooks, skills and agents into the Claude config dir, and registers the hooks in its `settings.json`. The config dir is `$CLAUDE_CONFIG_DIR` when that is set, else `~/.claude`; install prints it first. The registered hook commands name `${CLAUDE_CONFIG_DIR:-$HOME/.claude}`, so they follow the variable when the hook runs. On Windows with Git installed outside `C:\Program Files\Git`, set `CLAUDE_CODE_GIT_BASH_PATH` to its `bash.exe` so Claude Code runs the hooks through Git Bash, which expands that expression.

One install lives in one config dir. To move it, run `./install.sh --uninstall`, then install with the new `CLAUDE_CONFIG_DIR`; install stops, changing nothing, when the install is in another config dir. An install made before the manifest below sits in `~/.claude`, so before setting `CLAUDE_CONFIG_DIR` the first time, run `./install.sh --uninstall` with it unset.

Running it twice changes nothing. It records everything it creates (links or copies, its own directories, and its hooks in `settings.json`) in `${XDG_STATE_HOME:-~/.local/state}/orca/install.manifest`, and uninstall reads that record. Its own directories are `hooks`, `skills` and `agents` in the config dir, `~/.local/bin` and the state dir; generic parents it creates on the way, such as `~/.local`, `~/.local/state` or a fresh config dir, are not recorded, since other programs write there. A rerun keeps one entry per Orca hook, rewriting only the command of one already there. `settings.json` is written only when it changes, keeping its mode, and through a symlink when it is one; its pre-install bytes are saved so uninstall can put them back.

It never removes what it did not create: a skill, agent, `orca-lc` or hooks directory at an install path that is not a link into an Orca checkout or a copy of something Orca shipped (a third-party `grilling` skill, say, or a copy edited by hand) is kept, even with `--force`, and reported, and the install still exits 0. Move it aside and rerun to use Orca's. When the install belongs to another Orca checkout, it stops and changes nothing; `--force` only moves the install to the checkout it runs from.

Link mode and copy mode: where symlinks work (Linux, macOS, Git Bash with Windows Developer Mode) the targets are links into the checkout, so a `git pull` updates them. Where they do not (Git Bash without Developer Mode) install copies instead, says so, and the copies change only when you rerun `./install.sh` after a pull. A copy you edited is kept and reported as `edited since install`.

Recommended tools come last, after Orca is installed. On a terminal, install asks before each one it has a command for (`[y/N]`); with no terminal it asks nothing and installs nothing unless `--yes` is given. Orca's own `grilling` skill is the default; the mattpocock-skills plugin is offered only with `--grilling-fallback` (or when Orca's skill is not in place), for when Orca's skill behaves strangely. It installs the whole mattpocock-skills set, not just `grilling`.

| Flag | What |
|---|---|
| `--yes` | install every missing recommended tool that has a command for this platform, without asking |
| `--no-optional` | skip the recommended tools; only list the ones present |
| `--grilling-fallback` | also offer the mattpocock-skills plugin |
| `--force` | move an install made from another Orca checkout to this one |
| `--uninstall` | remove what install created; takes no other flag |
| `--help` | show the usage |

`--yes` and `--no-optional` exclude each other, as do `--grilling-fallback` and `--no-optional`. A wrong flag exits 2; a missing required tool or another refusal exits 1.

### Update

```bash
git pull && ./install.sh
```

New skills, agents and hooks are linked or copied, ones no longer shipped are removed when they are still Orca's, and in copy mode stale copies are refreshed.

### Uninstall

```bash
./install.sh --uninstall
```

It removes the links and copies install recorded, its own directories once they are empty (generic parents such as `~/.local` and the config dir stay), and its hooks from `settings.json`: the saved original goes back byte for byte when nobody edited the file since, otherwise only Orca's hooks are removed. It leaves the checkout, the tools and every per-project `.orca/` alone. Each path it leaves in place gets a `left: <path> (<reason>)` line, and then it exits 1; with nothing left it exits 0.

## Quickstart

[Getting started](docs/getting-started.md) takes a repository from `orca-lc init` to a first ticket; [Troubleshooting](docs/troubleshooting.md) covers the first messages you may meet.

## Configuration

`.orca/config.json`, one per repository, never committed; `orca-lc init` writes it. Every key, with its type, default and an example, is in the [configuration reference](docs/configuration.md).

## Contributing

See [PROJECT_PLAN.md](PROJECT_PLAN.md) for goals, rules and how changes land.

Run the tests with `bash tests/run.sh`, or name files to run only those. The suite needs bash, git, jq and the common Unix tools; `tests/run.sh` also needs `realpath`, `od` and `/dev/urandom`, and a run fails when `realpath` does; each file runs in throwaway repos under a temp dir with its own `HOME`. The suite clears the calling session's `ORCA_*` and `HERDR_*` variables, so it gives the same result from any tab.

The suite never deletes a `HOME`: a case that needs a fresh one gets a new empty dir in its sandbox, and the old one goes when the sandbox does. Every directory the harness deletes goes through `safe_rm` (`tests/safe-rm.sh`), which resolves symlinks and refuses `/`, the real `HOME` and every directory above it, anything outside the run's temp root, and any directory without the run's `.orca-test-dir` marker; outside the harness files that is a rule for test authors, not a check. Each test file gets its own temp root with `HOME` inside it, and `temp_dir` stops the file unless `mktemp -d` gave a directory under that root. Any of HUP, INT, QUIT, ILL, TRAP, ABRT, BUS, FPE, USR1, SEGV, USR2, PIPE, ALRM, TERM, XCPU, XFSZ, VTALRM, PROF or SYS to `tests/run.sh`, and the end of each file, leaves no process in the file's own process group; a process that starts its own group or session is not covered (#354), nor is a file whose wrapper process alone gets a KILL, or a signal it does not trap, from outside (the OOM killer, for one): its test runs on while its temp dir is deleted. `tests/run.sh` counts a file whose real path `realpath` cannot give as a failure, whatever its name, and skips any other file that is not a `*.test.sh`. The tree check (temp-safety case 7) checks only that temp dirs come from `temp_dir`, that every test file starts with the guard line, that no `rm` takes a whole `HOME`, and that the harness files (`run.sh`, `lib.sh`, `install-lib.sh`, `safe-rm.sh`) delete a variable path only through `safe_rm`. Run the suite only through `tests/run.sh`, `orca-lc test-affected` or `orca-lc gate`, and never set `TMPDIR`, `ORCA_TEST_TMP` or any other `ORCA_TEST_*` by hand.

Turn on the leak check once per clone: `git config core.hooksPath .githooks`. The pre-push hook runs this checkout's own `bin/orca-lc leak-check --pre-push`, so it needs no install, and refuses commits carrying any term from `~/.config/orca/denylist` or `.orca/denylist`, both untracked. Syntax follows `.gitignore`: one pattern per line, `#` comments, `*` wildcard, `!` re-allows, last match wins; matching ignores case and hits whole words only.

## License

[Apache-2.0](LICENSE)
