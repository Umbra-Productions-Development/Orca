# Troubleshooting

The messages a new user meets first, as Orca prints them, with the cause and the fix. Angle brackets stand for the values filled in at run time. A message from a hook ends with `If this block was unexpected, record it: /discover`, left out below.

## Push refused: gate marker stale

```
orca-lc: git push blocked: gate marker missing or stale for <worktree>. Run 'orca-lc gate' there and push only after it passes.
```

The session context shows `gate=stale`.

**Cause:** `orca-lc gate` has not passed on this exact tree. Any commit or edit after the gate, or a change to `.orca/config.json`, `.env` or a leak-check denylist, makes the marker stale.

**Fix:** run `orca-lc gate` in that worktree, then push. A tree that already passed skips the gate and says so; `orca-lc gate --force` reruns it.

## Gate timed out

```
ORCA_GATE_TIMEOUT
```

`orca-lc gate` exits 124.

**Cause:** the gate ran longer than `gateTimeoutMin` minutes (30 when unset) and was stopped.

**Fix:** find what hung in `<gitdir>/orca-gate.log` (`git rev-parse --git-dir`). When the gate is simply slow, raise `gateTimeoutMin` in `.orca/config.json`; `0` sets no limit. For an agent calling the gate, keep its tool timeout above the limit too (in Claude Code, `BASH_MAX_TIMEOUT_MS` in the `env` of the user's settings, for example `2400000` for 30 minutes).

## A hook did not fire

No `orca-lc: project=…` context line at session start, or a push, merge or test edit that Orca should block goes through.

**Cause:** one of:

- `install.sh` was never run, or ran before a `git pull` that added a hook (copy mode needs a rerun after every pull).
- Claude Code runs with a different config dir than the one Orca was installed into. Install registers the hooks in the `settings.json` of `$CLAUDE_CONFIG_DIR`, else `~/.claude`, and prints that dir first.
- The repository has no `.orca/config.json` at its top level. Every hook stays quiet in a repository without it; in a worktree it is read through the `.orca` link that `orca-lc worktree up` makes.

**Fix:** run `./install.sh` from the Orca checkout with the same `CLAUDE_CONFIG_DIR` Claude Code uses, check that `orca-lc help` runs, and run `orca-lc init` in the repository's main checkout. Start a new Claude Code session afterwards.

## A session is waiting at a prompt

```
orca-lc: <name> is waiting at a prompt in tab '<tab>' (pane <pane>):
  herdr: <herdr's error>
  | <the pane's last lines>
Answer it there, then rerun this command.
```

**Cause:** the Claude Code session `role start` opened stopped at a startup prompt (trusting the folder, a login, an update) and never reached its own prompt.

**Fix:** go to that tab, answer the prompt, then rerun the same `orca-lc role start` command; it sends only what is still missing. If sessions are slow to start rather than stuck, raise `roleStartTimeoutMs`.

## herdr has not reported a session id

```
orca-lc: herdr has not reported a session id for <name> yet; rerun this command in a few seconds. If it keeps failing, check tab '<role>' or retire the session (orca-lc role retire <ticket> <role>) and rerun
```

**Cause:** `role start` needs the Claude session id of the session it opened, and herdr learns it from a hook that its Claude Code integration adds at session start. Without the integration herdr never reports one; with it, a session that is slow to start may not have reported it yet.

**Fix:** check `herdr integration status`; when it does not show `claude: current`, run `herdr integration install claude` and rerun the command. Otherwise wait a few seconds and rerun, or look at the tab for a session that did not start.

## `role start` refuses on memory

```
orca-lc: only <n> MB of memory available, under minFreeMemMb <min>. Idle sessions on <ticket> to retire (orca-lc role retire <ticket> <role>): <roles>
```

When no session is idle, the second sentence reads `No session on <ticket> is idle; retire one once it reports`.

**Cause:** available memory is already below `minFreeMemMb` (3000 when unset), so `role start` does not open another Claude Code session.

**Fix:** retire an idle session with `orca-lc role retire <ticket> <role>`, then rerun. Reusing a session (`--new`) or `--replace` skips the check. On a machine that runs fine with less, lower `minFreeMemMb`.

## Two tickets' stacks use the same ports

A stack fails to start with an address already in use, while another ticket's stack is up.

**Cause:** a ticket's ports are `base + (ticket number mod slots) × step + position`, so tickets whose numbers differ by a multiple of `slots` (100 by default) share ports, as can two ticket ids without a trailing number. Neighbouring tickets overlap too when `ports` has more entries than `step` (10 by default).

**Fix:** for two tickets in the same slot, edit the `<NAME>_PORT` lines in one worktree's `.env.local`: once written, that file is where the worktree's ports are read from. A larger `portScheme.slots`, set before the worktrees are made, separates tickets that far apart; `step` and `base` do not, since both tickets still get the same `number mod slots`. For neighbours that overlap, raise `step` to at least the number of entries in `ports`.

## `gh` uses the wrong account

`gh` answers 404 for a repository you can open in the browser, or acts as another account.

**Cause:** the repository's GitHub token is exported by its direnv `.envrc`, and the shell running `gh` did not load it.

**Fix:** run `gh` from inside the repository with direnv hooked into the shell, or `direnv exec <repo> gh …` from anywhere else. `orca-lc` itself runs `gh` through `direnv exec` when direnv is installed. To give each worktree the same `.envrc`, list it in `linkPaths`.

## `git merge` refused

```
orca-lc: git merge blocked: PRs merge on GitHub (gh pr merge). A local merge closes the PR without review.
```

**Cause:** Orca refuses `git merge` from a Claude Code session in a repository that carries `.orca/config.json`.

**Fix:** merge the PR on GitHub. To bring the base branch into a ticket branch, rebase onto it instead (`git rebase origin/<baseBranch>`).

## Test file edit refused

```
orca-lc: test file edit blocked. Fixing code must not weaken its checks. If the test itself is wrong or a scenario is missing, run 'orca-lc test-lock on' in the worktree that holds the file and say why in the commit body.
```

**Cause:** the edited path matches `testGlob`, and test files are locked by default.

**Fix:** when the code is wrong, fix the code. When the test itself is wrong or a scenario is missing, run `orca-lc test-lock on` in the worktree that holds the file, make the change, say why in the commit body, then `orca-lc test-lock off`. When the path is not a test at all, narrow `testGlob` (see the [configuration reference](configuration.md#testglob)).

## Install stops: the install belongs to another checkout

```
install.sh: <path> belongs to the Orca checkout at <other checkout>, not this one
install.sh: run ./install.sh --force to switch the install to <this checkout>
install.sh: nothing changed
```

**Cause:** Orca is already installed from another clone or worktree of Orca, and `install.sh` never moves an install silently.

**Fix:** run `./install.sh` from the checkout the install belongs to. To move the install to this checkout on purpose, run `./install.sh --force` here.

## Install stops: the install is in another config dir

```
install.sh: installed into <old dir>, not <new dir>; run ./install.sh --uninstall with CLAUDE_CONFIG_DIR=<old dir> first
install.sh: nothing changed
```

**Cause:** `CLAUDE_CONFIG_DIR` differs from the config dir Orca was installed into. One install lives in one config dir.

**Fix:** run `CLAUDE_CONFIG_DIR=<old dir> ./install.sh --uninstall`, then `./install.sh` with the new `CLAUDE_CONFIG_DIR`. To keep the old dir instead, unset or reset `CLAUDE_CONFIG_DIR` to it and rerun.
