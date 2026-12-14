Line numbers are as of this change's base branch, the same lines issue #347 cites. The section "Extra safety (user decisions, 2026-12-14)" uses this branch's lines as of that date. Where it changes something an earlier section says, that section carries a "Superseded on 2026-12-14" note.

## Runner (`tests/run.sh`)

### Temp root

`root=$(mktemp -d)` is checked: the result must be non-empty and a directory. Otherwise run.sh prints `run.sh: mktemp -d failed` on stderr and exits 1. The check comes before the EXIT trap is set and before any file runs.

### One process group per file

Each file starts the way `run_gate` in `bin/orca-lc` starts the gate:

- `set -m`
- `bash -c '…' … </dev/null &`
- `pid=$!`
- `set +m`
- `wait "$pid"`, with its stderr dropped so bash's job-status line for a killed file stays out of the output.

What this gives:

- The file's shell leads its own process group, so the group id is its pid, which is `$$` inside the file. Every case subshell, every `$(...)` and every child the file starts is in that group, unless it moves itself out.
- The file starts with INT at its default. A job started without `set -m` ignores INT, and so do its children.
- stdin is `/dev/null`, so a file in a background group never stops on a terminal read. `run_gate` already gives `run.sh` `/dev/null`.

### Stopping a file

The stop routine, in order:

1. TERM the group: `kill -TERM -- "-$pid"`.
2. Poll `kill -0 -- "-$pid"` for up to 10s.
3. KILL the group if anything is left.
4. Wait until the group is gone.
5. Clear `pid`.

Clearing `pid` only once the group is gone means a later signal can never hit a group id that has since been reused.

Two things run it:

- **Signals.** `trap … TERM HUP INT`. The handler first ignores further signals, then:
  - runs the stop routine if a file is running;
  - exits 128+signal: TERM 143, HUP 129, INT 130;
  - the EXIT trap removes `$root` only after that.

  Forwarding is needed because a signal reaches the file's group only when it is sent there:
  - a tool killing the command sends TERM to run.sh's pid or group;
  - a closing terminal's HUP and Ctrl-C's INT go to the foreground group.
- **Leftovers.** When a file's shell exits, normally or not, while its group still has members (a background child the file left behind), the stop routine runs before `rm -rf "$root/$total"`.

A file that is stopped leaves no `.ok` marker, so run.sh prints its existing line `FAIL: failed asserts, or exited before its end`.

## `stop_file` and `temp_dir` (`tests/lib.sh`)

### lib.sh start check

lib.sh refuses to start when `$TMPDIR` is not an existing directory. Right after setting `TMPDIR`, it prints `  FAIL: lib.sh: TMPDIR is not an existing directory: <dir>` and exits 1.

### `stop_file <reason>`

1. Prints `  FAIL: <reason>; stopping this test file` on **stderr**. stdout may be a `$(...)` that dies with the file.
2. Runs `kill -TERM -- "-$$"`.
3. Then `exit 1`.

`$$` is the file's shell in every subshell. Under run.sh that shell leads the group, so one kill ends the file, its case subshells and the substitution `stop_file` runs in.

When the file is not its own group, the kill finds no group and `exit 1` is the fallback. The kill cannot reach any other group: no group can carry the id of a live process that does not lead it.

`stop_file` uses builtins only, because the regression fixtures run it with a stub-only PATH.

### `temp_dir <var>`

It runs `mktemp -d` and accepts the result only when all three hold:

- it is non-empty;
- it is a directory;
- it lies under `"$ORCA_TEST_TMP"/`.

It then assigns the result to `<var>` with `printf -v`. Anything else ends in `stop_file "temp_dir: mktemp -d gave '<value>' (status <n>) under TMPDIR=<dir>"`.

It assigns by name instead of printing because `exit` inside `$(...)` ends only the substitution. Callers that run inside one include:

- 42 `$(new_repo)` calls in 23 files;
- base.test.sh's `stale_repo`;
- init.test.sh's `fresh`.

Its own locals carry a `_temp_dir_` prefix so `printf -v` never lands in one of them. Apart from `mktemp` it uses builtins only.

### Call sites

There are 30 `$(mktemp -d)` calls in 16 files:

- `run.sh`'s root keeps its own check (above).
- The other 29 go through `temp_dir`:
  - lib.sh `new_repo` (:29);
  - the `links_ok` probe and `sandbox` (install.test.sh :9 and :22, moving to install-lib.sh);
  - base.test.sh :5 (`stale_repo`), :87, :108, :123;
  - gate.test.sh :28;
  - handoff.test.sh :3, :58, :79, :122;
  - hook-push.test.sh :12;
  - hook-session-start.test.sh :61;
  - hook-stop.test.sh :27;
  - init.test.sh :4, :229;
  - install-config-dir.test.sh :6;
  - pretool-edit-lock.test.sh :18;
  - pretool-edit-lock-worktree.test.sh :37, :41, :57, :82;
  - role-sessions.test.sh :4;
  - stack.test.sh :3, :7 (`squash_merge`), :52, :97;
  - wait-on-completion.test.sh :107.

Each form has a direct rewrite:

| Today | Becomes |
|---|---|
| `x=$(mktemp -d)` | `temp_dir x` |
| `c=$(mktemp -d)/clone` | `temp_dir c; c=$c/clone` |
| `local c; c=$(mktemp -d)` | `local c; temp_dir c` |
| `export GH_STUB; GH_STUB=$(mktemp -d)` | `export GH_STUB; temp_dir GH_STUB` |

The `rm -rf "$r/.orca"` lines in init.test.sh and the `rm -rf "$sk/…"` lines in the install-keep and install-config-dir tests need no change: their variables now come from `temp_dir` or a sandbox that `temp_dir` built.

## Sandbox, guard and `reset_home` (`tests/install-lib.sh`)

### The move

Everything below moves from `install.test.sh` to a sourced `tests/install-lib.sh`, verbatim and in a commit of its own, before any behaviour change:

- `INSTALL_CMDS`;
- the `links_ok` probe;
- `wrap`, `stub`, `sandbox`, `guard`, `inst`, `one` and `both`;
- `h` and `no_generic`, only if something that moves calls them.

`install.test.sh` sources it with `. "$ORCA_SRC/tests/install-lib.sh"`. Case helpers such as `snapshot`, `put` and `seed_settings` stay in `install.test.sh`. The name has no `.test.sh` ending, so run.sh never runs the file as a test.

### `sandbox`

- `temp_dir d` replaces `d=$(mktemp -d)`.
- Building the sandbox stops the file through `stop_file` when any of these fails: the `mkdir -p "$d/bin" "$d/home"`, the `git clone`, the `rm -rf` of the clone's copied dirs, or the `cp -R`. (Superseded on 2026-12-14: the `rm -rf` becomes an `mv`; see "Harness deletes".)
- The HOME check becomes `case $HOME in "$d"/?*) ;; *) stop_file …;; esac` and stops the file.
- The link-mode `return 1`, which means SKIP and which `one()` turns into `exit 0`, is unchanged. `sandbox` returns 1 for that reason only.
- `one()`'s `trap 'rm -rf "$d"' EXIT` is set only after `sandbox` succeeds, so by then `$d` came from `temp_dir`.

### `guard`

`CLAUDE_CONFIG_DIR`, when set, must be under `"$d"/?*` and `$d` must be non-empty. Otherwise `guard` calls `fail` and exits the case subshell with a non-zero status. `inst` is never called inside `$(...)` or a pipeline (lines 314 and 367 feed it with `< <(...)`), so that exit ends the case.

### `reset_home`

`reset_home` refuses, through `stop_file`, unless all of these hold:

- `$d` lies under `"$ORCA_TEST_TMP"/` and is still a directory;
- `$HOME` is non-empty and lies under `"$d"/`.

Then it runs `rm -rf "$HOME"` and `mkdir -p "$HOME"`.

Superseded on 2026-12-14: `reset_home` deletes nothing. It makes a new home dir and points `HOME` at it; see "`SANDBOX_HOME`, `point_home` and `reset_home`". The 15 sites below still call it.

It replaces the 15 sites:

| Line | Today | Becomes |
|---|---|---|
| :210 | `rm -rf "$HOME" "$d/cfg"; mkdir "$HOME"` | `reset_home; rm -rf "$d/cfg"` |
| :312, :702, :786, :791, :809, :828, :844, :909 | `rm -rf "$HOME"; mkdir "$HOME"` | `reset_home` |
| :371, :785, :789, :799, :827, :883 | `rm -rf "$HOME"; mkdir -p "$C…"` | `reset_home; mkdir -p "$C…"` |

These stay as they are, since everything above them now comes from a checked sandbox:

- `rm -rf "$T"` at :653 and :655, where `T` is `$C/skills/<name>`;
- `rm -rf "$C/skills"` at :845.

The `links_ok` probe uses `temp_dir _p`. (Superseded on 2026-12-14: the probe no longer deletes `$_p`.)

## Regression tests (`tests/temp-safety.test.sh`)

### Containment

These rules keep a regression from ever reaching the real `rm` or a path outside the test's own TMPDIR:

- Every fixture and stub lives under the test's own `$TMPDIR`. Each fixture runs through a nested `"$ORCA_SRC/tests/run.sh"`, so a `stop_file` kill ends only that fixture's group.
- Every nested run.sh starts with `$TMPDIR/rmonly` first on PATH. It holds a recording `rm` that appends its arguments to the log and deletes nothing. Even run.sh's own cleanup of its root never reaches the real `rm`; the outer runner removes the leftovers with the test's TMPDIR.
- After sourcing `lib.sh` (and `install-lib.sh`), each fixture body sets `PATH` to `$TMPDIR/stubs` alone. That directory holds:
  - recording `rm`, `mkdir`, `git`, `cp`, `ln` and `chmod`, plus `mv` since 2026-12-14;
  - the case's `mktemp`.

  The stubs are `/bin/sh` scripts that use only builtins and have the log path baked in.
- The fixture redefines `wrap` and `stub` so they only record. The real ones write `> "$d/bin/$1"`, a shell redirect that no PATH stub can intercept; with an empty `$d` that is `/bin/<tool>`.
- The sandbox cases run in link mode. Copy mode writes `$d/bin/ln` through the same kind of redirect. The fixture sets `links_ok=1` so link mode also runs where symlinks are missing.
- There is no root skip. Under these rules a regression running as root still reaches only stubs.
- A nested run.sh that might leave a process behind writes its output to a file, not a `$(...)`, so a stray fixture cannot hold the test open.

### Cases

**Cases 1 to 4: `sandbox` refuses a bad temp dir.** Each fixture runs `one t_mark link`, where `t_mark` writes a marker:

1. `TMPDIR=$TMPDIR/gone`. The `mktemp` stub runs the real `mktemp` through its baked-in path, so it fails as it did in the incident.
2. `mktemp` prints nothing and exits 0.
3. `mktemp` prints the path of a regular file under the fixture's TMPDIR.
4. `mktemp` prints a directory outside the fixture's `ORCA_TEST_TMP` but inside the test's own TMPDIR.

For each, the test asserts:

- the marker is absent;
- the output carries `temp_dir`'s FAIL reason;
- the nested run.sh reports the file failed;
- every path in the stub log lies under the test's TMPDIR.

**Case 5: a temp failure inside `$(new_repo)`.** The fixture runs `r=$(new_repo); : > "$MARK"`, with `mktemp` printing an outside directory as in case 4. The assertions are case 1's.

The missing marker shows the stop reaches past the substitution. The case deliberately does not use an empty `$d`: then `new_repo`'s `echo … > "$d/repo/README"` would target `/repo`, which a regression running as root could write.

**Case 6: runner signals.** It runs for each of TERM, HUP and INT:

1. The fixture records `$$` and a background `sleep`'s pid, waits, and writes a marker after the wait.
2. The test starts the nested run.sh in the background under `set -m`. Without job control a background job starts with INT ignored, and bash cannot trap a signal ignored on entry; `run_gate` has the same note.
3. The test waits, bounded, for the pid file.
4. It sends the signal to run.sh's pid only, as in the incident.
5. It waits for run.sh.

It asserts:

- run.sh exits 128+signal;
- both recorded pids are already gone when run.sh has exited, with no grace period;
- the fixture's marker is absent;
- the stub log is clean.

On failure the test KILLs any recorded pid that is still alive, so a regression leaves nothing running. The pattern follows `signal_gate` in gate.test.sh.

**Case 7: tree check.** In `tests/*.sh`, skipping its own file, which names both strings as patterns:

- `$(mktemp` appears only in `temp_dir` in lib.sh and in run.sh's root;
- `rm -rf "$HOME"` appears only in `reset_home` in install-lib.sh.

The failure message names the helper to use.

Superseded on 2026-12-14: the `rm -rf "$HOME"` check and its `reset_home` exception are replaced; see "Tree check (case 7, widened)".

### Running the cases before the fix

Cases 1–7 are written right after the move and before any fix, and run through `orca-lc test-affected`. Each must fail there and pass after its fix. This reproduces the empty-`$d` path, which is safe only because of the containment rules above.

## README

A new paragraph in Contributing, right after "Run the tests with `bash tests/run.sh`…", says:

- the suite deletes and recreates a sandbox `HOME` (`tests/install.test.sh`);
- what keeps the real one safe:
  - each file gets its own temp root, with `HOME` inside it;
  - `temp_dir` stops the file unless `mktemp -d` gave a directory under that root;
  - `reset_home` refuses a `HOME` outside the case's sandbox;
  - a TERM, HUP or INT to `tests/run.sh` stops the running file's whole process group before the temp root is removed;
- run the suite only through `tests/run.sh`, `orca-lc test-affected` or `orca-lc gate`, and never set `TMPDIR` or `ORCA_TEST_TMP` by hand.

Superseded on 2026-12-14: the paragraph is rewritten; see "README (2026-12-14)".

## Extra safety (user decisions, 2026-12-14)

The user's goal: make the suite extra safe, so that it can never delete a critical HOME. Four rules follow from it:

- No test code deletes a HOME. A HOME reset makes a new dir and points at it.
- Every harness delete goes through one guarded `safe_rm`.
- `safe_rm` deletes only a directory that carries this run's marker.
- Neither `orca-lc test-affected` nor `tests/run.sh` runs a file that is not a test. This ends the fork bomb.

"Harness" here means the files under `tests/` whose names do not end in `.test.sh`: `run.sh`, `lib.sh`, `install-lib.sh` and the new `safe-rm.sh`. "Case code" means the `*.test.sh` files.

### The fork bomb

How it happens:

- `cmd_test_affected` in `bin/orca-lc` (:385–393) passes every path `codegraph affected` prints to `testCommand`.
- codegraph counts `tests/lib.sh` and `tests/run.sh` as affected test files.
- Orca's `testCommand` is `bash tests/run.sh`, which sources each file it is given.
- Given `run.sh` itself, run.sh recursed about 8,300 levels on this branch. A failed fork also left `$(mktemp -d)` empty.

Two fixes; either one alone stops it.

**`tests/run.sh` refuses a file that is not a test.** It checks every named file first, before `bash -n` and before sourcing:

- The name must end in `.test.sh`.
- The name of its real path (`realpath`, which run.sh already calls) must end in `.test.sh` too. That catches a `x.test.sh` link to `run.sh`.

Otherwise run.sh prints `  FAIL: not a test file: <path>`, counts the file as failed and never sources it. The default glob, `"$here"/*.test.sh`, already meets the check.

This is the fix that protects this branch. The `orca-lc` on PATH is the installed stable copy, not this branch's `bin/orca-lc`. So `testFiles` reaches this branch only once the change is merged and installed and Orca's config sets the key.

**`testFiles`, a new optional config key.** It is a regex, matched with `grep -E` (as `testGlob` is), against each repo-relative path `codegraph affected` prints.

- **Set:** `test-affected` passes only the matching paths to `testCommand`.
  - When any were left out, it prints `orca-lc: left out, not matching testFiles: <paths>` before the run.
  - When none is left, it prints `orca-lc: no affected test files` and the left-out line, runs nothing, and exits 0.
- **Absent or empty:** today's behaviour; every path passes.
- **Invalid regex** (grep exits 2): `die "testFiles is not a valid regex: <re>"`, and nothing runs.

Why a key rather than a hard-coded `*.test.sh`: `test-affected` serves every project, and vitest, jest and pytest projects name their tests differently. A hard-coded filter would make it run nothing there, and would break base.test.sh cases 4 and 14.

What the key touches. `bin/orca-lc` is in the diff, so the `applyChecks` entry for it is live:

- `bin/orca-lc`:
  - `cmd_test_affected`.
  - `init_defaults` (:1034) gains `testFiles: ""` right after `testCommand`. init.test.sh case 1 asserts the example's key order.
  - The help line for `test-affected` names `testFiles`.
- `orca.example.json`: `"testFiles": "\\.test\\.tsx?$"` after `testCommand`, matching the example's vitest runner.
- `README.md` config table:
  - a `testFiles` row after `testCommand`, saying how it differs from `testGlob`: `testFiles` filters what test-affected runs and matches a repo-relative path; `testGlob` drives the test lock and matches an absolute path;
  - the `testCommand` row says that, with `testFiles` set, test-affected passes only the files it matches.
- `docs/daily-use.md` (:91): the test-affected line says `testFiles` keeps non-test files out.
- No command or flag changes.
- `orca-lc evidence` stays as it is: it lists codegraph's affected files and runs none of them.

**Follow-up outside the diff, for the orchestrator:** set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`. That file is untracked: `.orca` is a link to the shared dir. Until the key is set, test-affected on Orca also passes the harness files, and run.sh FAILs them as `not a test file`. That is expected, and the per-file lines show the real results.

### `safe_rm` (`tests/safe-rm.sh`)

`safe_rm` lives in a new sourced file, `tests/safe-rm.sh`. The name has no `.test.sh` ending, so run.sh never runs it as a test. Both `run.sh` and `lib.sh` source it, so there is one definition. run.sh cannot source lib.sh instead: lib.sh needs `ORCA_TEST_TMP`, and when sourced it makes `HOME`, `bin/` and stubs.

The file holds two functions:

- **`resolve_dir <var> <dir>`** assigns `<dir>`'s real path to `<var>` with `printf -v`. It resolves the path with `cd -P -- <dir> && pwd -P` in a subshell, so every symlink is followed. It returns 1 when `<dir>` is not a directory. Its locals carry a `_resolve_dir_` prefix, as `temp_dir`'s do. `guard` uses it too.
- **`safe_rm <dir> [<base>]`** deletes `<dir>` only when every check below holds. `<base>` defaults to `ORCA_TEST_ROOT`.

All of `safe_rm`'s checks run before any `rm`:

1. `<dir>`, `<base>`, `ORCA_TEST_TOKEN` and `ORCA_TEST_REAL_HOME` are all non-empty.
2. `<dir>` itself is not a symlink.
3. A path that does not exist at all is already gone: `safe_rm` returns 0 and deletes nothing.
4. `<dir>`, `<base>` and `ORCA_TEST_REAL_HOME` each resolve through `resolve_dir`.
5. The resolved dir is not `/`.
6. It is not the resolved real HOME, and the real HOME does not lie under it.
7. It lies strictly under the resolved `<base>`.
8. `<dir>/.orca-test-dir` is a regular file, not a symlink, and its first line (`read -r <`) is exactly `ORCA_TEST_TOKEN`.

Then it runs `rm -rf -- <resolved dir>` and returns rm's status.

A refusal prints `safe_rm: refused <dir>: <reason>` on stderr and returns 1. `safe_rm` never stops anything itself; each caller decides what a refusal does (see "Harness deletes").

Apart from `rm`, it uses builtins only: `cd -P`, `pwd -P`, `[`, `read` and `case`. It calls `rm` by its bare name, so a recording stub first on PATH intercepts it. That is how the regression fixtures can run it with a PATH of stubs alone.

### Marker, token and the run's env

**Token.**

- run.sh makes one per run: 16 bytes of `/dev/urandom` as 32 hex characters, from `od -An -N16 -tx1 /dev/urandom | tr -d ' \n'`.
- Anything other than 32 hex characters gives `run.sh: cannot make a run token` and exit 1, before the root is made.
- The token lives in `ORCA_TEST_TOKEN`, exported to every test file, and in each marker.
- A nested run.sh makes its own token.

**Marker.** The marker is `.orca-test-dir`: the token and a newline, written with `printf >`. Who writes it, and what a failed write does:

| Written by | Into | When | A failed write |
|---|---|---|---|
| run.sh | `$root` | right after the root check, before the EXIT trap | `run.sh: cannot mark <root>`, exit 1; the root is left |
| run.sh | each `$root/<n>` | right after its `mkdir` | exit 1, keeping `$root` (see "run.sh's own root") |
| `sandbox` | `$d` | right after `temp_dir d` | `stop_file` |

- The marker never goes into a HOME. install.test.sh's exact listing of `$HOME` (:451) and its snapshots therefore see nothing new.
- `temp_dir` marks nothing. Its dirs are never deleted one by one; they go with the file's dir.

**The run's env.** run.sh exports three more names next to `ORCA_TEST_TMP`:

- `ORCA_TEST_REAL_HOME` is run.sh's own `HOME`, resolved.
  - It is always run.sh's own: an inherited value is overwritten, so a caller cannot point it elsewhere.
  - An empty `HOME`, or one that does not resolve, gives `run.sh: HOME is not an existing directory` and exit 1, before the root is made.
  - A nested run.sh records the outer file's sandbox HOME. The real HOME stays safe there through containment: the nested root sits inside the outer one.
- `ORCA_TEST_ROOT` is `$root`, resolved.
- `ORCA_TEST_TOKEN` is the token.

The `ORCA_TEST_` prefix keeps them through PR #325, which clears every other exported `ORCA_*` in lib.sh.

lib.sh refuses to start unless all three are non-empty. The check sits next to its TMPDIR check and gives a FAIL line and exit 1.

### run.sh's own root

- Before `mktemp -d`, run.sh resolves `${TMPDIR:-/tmp}` into `base`.
- The root check now also requires the resolved `$root` to lie strictly under `base`. Otherwise run.sh prints `run.sh: mktemp -d gave a dir outside <base>: <root>` and exits 1, before the EXIT trap is set.
- The EXIT trap runs `safe_rm "$root" "$base"`.
- **A refusal in run.sh** (of `$root/<n>` or of `$root`): run.sh prints `run.sh: kept <root>` after `safe_rm`'s line, clears its EXIT trap and exits 1. Nothing more runs.

### Harness deletes

Line numbers here are this branch's.

| Today | Becomes |
|---|---|
| run.sh:11 `trap 'rm -rf "$root"' EXIT` | `safe_rm "$root" "$base"`; a refusal keeps `$root` and exits 1 |
| run.sh:49 `rm -rf "$root/$total"` | `safe_rm "$root/$total"`; a refusal keeps `$root` and exits 1 |
| install-lib.sh:70 `one()`: `trap 'rm -rf "$d"' EXIT` | `trap 'safe_rm "$d" \|\| stop_file "one: …"' EXIT` |
| install-lib.sh:8 `links_ok` probe: `rm -rf "$_p"` | dropped; `$_p` goes with the file's dir (Q3) |
| install-lib.sh:32 `sandbox`: `rm -rf "$d/src/bin" "$d/src/hooks" "$d/src/skills" "$d/src/agents"` | `mkdir "$d/clone-dirs"`, then one `mv` of the four into it, each with `\|\| stop_file`. The clone ends up exactly as today, and `$d`'s removal takes them (Q2) |
| install-lib.sh:55 `reset_home`: `rm -rf "$HOME"; mkdir -p "$HOME"` | no delete (next section) |

The cases' own removals stay as they are, outside `safe_rm`. Among them:

- `rm -rf "$d/cfg"`, `"$T"` and `"$C/skills"` in install.test.sh;
- `"$r/.orca"` and `rm "$HOME/.claude.json"` in init.test.sh;
- `"$sk/…"` in install-keep.test.sh and install-config-dir.test.sh.

Each deletes a fixture inside a dir the harness built and checked, and none names a HOME whole. The widened tree check keeps it that way.

The sandbox's `mv` means `mv` joins the temp-safety kit's recording stubs, since a fixture body runs with stubs alone.

### `SANDBOX_HOME`, `point_home` and `reset_home`

- `SANDBOX_HOME` is the test-owned name for the sandbox HOME. `HOME` stays the variable install.sh and orca-lc read, and case code keeps using `$HOME`.
- **lib.sh** sets `SANDBOX_HOME=$TMPDIR/home` and `export HOME=$SANDBOX_HOME`. install-keep.test.sh's start check (`"$HOME" = "$ORCA_TEST_TMP/home"`) holds as before.
- **`point_home <dir>`**, in install-lib.sh, sets:
  - `SANDBOX_HOME=<dir>`;
  - `export HOME=$SANDBOX_HOME`;
  - `C=$HOME/.claude`;
  - `M=$HOME/.local/state/orca/install.manifest`.

  `sandbox` calls `point_home "$d/home"` in place of its `export HOME=` and its `C=` and `M=` assignments. `SRC=` stays where it is.
- **`reset_home`**:
  1. runs the same `$d` checks as today: `$d` lies under `"$ORCA_TEST_TMP"/` and is still a directory. `SANDBOX_HOME` must lie under `"$d"/?*`.
  2. makes the next `$d/home.<n>`, with n counting from 1 in the case's shell. It uses `mkdir` without `-p`, so a path that already exists stops the file.
  3. runs `point_home "$d/home.<n>"`.

  It deletes nothing. The old home stays in `$d` until `one()`'s `safe_rm "$d"`.

  It must run in the case's own shell to re-point the variables. All 15 sites do: none is inside `$(...)`. None is in a case that sets its own `C` or `M`: t_orca_dirs_cfg and t_orca_dirs_xdg call no reset. The site table under "`reset_home`" above is unchanged.

  No case carries an old HOME path across a reset:
  - each reads `$HOME`, `$C` and `$M` again after it;
  - every `snapshot "$HOME"` taken before a reset is compared before it;
  - `snapshot` lists relative paths.

  Apply re-checks this at each site it touches.

### `guard` checks HOME

`install.sh --uninstall` deletes Orca's files under HOME. Some cases rerun `inst` with `HOME=$sp` (t_home_spelling, t_home_spelling_uninst).

`guard` runs before every `inst`. It now also fails the case and exits its subshell unless all of these hold:

- HOME, resolved through `resolve_dir`, is a directory strictly under the resolved `$d`;
- it is not the resolved `ORCA_TEST_REAL_HOME`;
- it is not a dir above the real HOME.

Resolving accepts the `$H/` spelling.

### Tree check (case 7, widened)

Case 7 keeps its `$(mktemp` check and that check's allow-list exactly as they are. Two checks replace its `rm -rf "$HOME"` check:

1. **No `rm` of a whole HOME, anywhere in `tests/*.sh`.** A line is flagged when an `rm` command has an argument that names `HOME` or `SANDBOX_HOME` whole.
   - The `rm` command: the word `rm` after the line start, whitespace, or one of ``; & | ( { ` / \ ' "``, then whitespace.
   - The argument: `$HOME` or `${HOME}`, quoted or not, alone or followed by `/`, `/.`, `/*` or `/.*`, with the closing quote anywhere in it. The same for `SANDBOX_HOME`.
   - Any flags, and any argument position.
   - A path below the home passes, such as init.test.sh's `rm "$HOME/.claude.json"`.
   - There is no allow-list; the `reset_home` entry goes.
2. **No harness `rm` of a variable path outside `safe_rm`.** In `run.sh`, `lib.sh`, `install-lib.sh` and `safe-rm.sh`, an `rm` command with a `$` in its arguments appears only in `safe_rm`. The allow-list is `^safe-rm\.sh:[0-9]+:safe_rm:`.

Comments count, as they do today, and the case still skips its own file, which names the patterns. `hits` finds a line's function by its `name() {` line and a `}` at column 0, so `safe_rm` is written in that shape.

Each matcher reads lines on stdin and prints the ones it flags. The case first feeds each matcher sample lines and checks its answers. A matcher that flags nothing, or flags everything, fails there before it checks the tree.

The HOME matcher must flag:

```
rm -rf "$HOME"
rm -rf $HOME
rm -rf "${HOME}"
rm -r "$HOME/"
rm -rf "$HOME"/*
rm -rf "$HOME/"*
rm -rf "$HOME"/.*
rm -fr -- "$SANDBOX_HOME/."
rm -rf "$d/cfg" "$HOME"
x=1; rm -rf "$HOME"
/bin/rm -rf "$HOME"
trap 'rm -rf "$HOME"' EXIT
```

It must pass:

```
rm "$HOME/.claude.json"
rm -rf "$HOME/.claude/skills"
rm -rf "$HOMEDIR"
confirm "$HOME"
mkdir -p "$HOME"
```

The harness matcher must flag `rm -rf "$root"`, `trap 'rm -rf "$d"' EXIT`, `rm -f "$x/y"` and `rm "$_p"`. It must pass `safe_rm "$d"` and `# rm -rf the dir`.

### New regression cases (`tests/temp-safety.test.sh`)

The new cases use the existing containment. Each fixture runs through a nested run.sh with `$k/rmonly` first on its PATH, and each fixture body runs with `$k/stubs` alone unless the case says otherwise. The kit's recording stubs gain `mv`.

**Case 8: run.sh refuses a non-test file.** A nested run.sh gets three files:

- `$k/plain.sh`, which writes a marker if it is ever sourced;
- `$k/link.test.sh`, a symlink to `plain.sh`, when symlinks work;
- a passing `$k/f.test.sh`.

The test asserts:

- a `not a test file` FAIL line for each of the first two;
- exit 1;
- the marker is absent;
- `f.test.sh` passed.

None of the inputs is run.sh, so a regression cannot fork-bomb.

**Case 9: `safe_rm` refuses.** In its setup, before PATH is cut to the stubs, the fixture builds its own world with the real tools:

- a root inside its TMPDIR;
- a marked fake real HOME two levels inside that root;
- the other dirs listed below.

It then sets `ORCA_TEST_ROOT`, `ORCA_TEST_TOKEN` and `ORCA_TEST_REAL_HOME` to these values and calls `safe_rm` once per case, recording each status and message to a file. Each of these must be refused: status 1, `safe_rm: refused` with the reason, and no `rm` logged for it.

- an empty argument;
- an unset token;
- an unset root;
- `/`;
- the fake real HOME;
- its parent, marked;
- a marked dir outside the root;
- the root itself;
- an unmarked dir inside the root;
- a dir whose marker holds another token;
- a dir whose marker is a symlink to a good marker;
- a symlink inside the root to a marked dir inside the root.

Two calls must succeed:

- a marked dir inside the root: one `rm` logged, with `-rf`, `--` and the resolved path;
- a path that does not exist: status 0, and nothing logged.

**Case 10: `reset_home` deletes nothing.** The fixture body puts the real PATH back behind `$k/rmonly`, because it needs a real `mkdir`. It then:

- builds `d` with `temp_dir`;
- marks it;
- makes `$d/home/keep`;
- runs `point_home "$d/home"`, then `reset_home` twice.

It asserts:

- no `rm` was logged;
- `HOME` and `SANDBOX_HOME` are `$d/home.2`, and that dir is empty;
- `C` and `M` lie under it;
- `$d/home/keep` and `$d/home.1` still exist.

Two more fixtures run `reset_home` with `d` outside the root and with `d` empty. Each must stop the file: the marker is absent and the FAIL reason is printed.

**Case 11: `guard` refuses a HOME outside the sandbox.** The fixture builds `d` and `$d/home` in its setup. It sets `SRC` to a dir whose fake `install.sh` writes a marker using builtins only, then runs `inst` once for each of these HOMEs:

- the fake real HOME;
- a dir above the fake real HOME;
- a dir outside `$d`;
- a symlink inside `$d` to a dir outside it.

Each must FAIL with guard's reason, and the marker must be absent. With `HOME=$d/home/`, the fake install.sh runs.

**Case 12: markers, and run.sh's refusal.** The fixture first checks that `$ORCA_TEST_ROOT/.orca-test-dir` and `$ORCA_TEST_TMP/.orca-test-dir` hold `ORCA_TEST_TOKEN`. It then writes another token into its own `$ORCA_TEST_TMP/.orca-test-dir`. The nested run.sh must:

- print `safe_rm: refused` and `run.sh: kept <root>`;
- exit 1;
- log no `rm` for its root or for the file's dir.

The sandbox's marker needs no case of its own: install.test.sh proves it. Without the marker, every case's cleanup is refused and stops the file.

**Case 7** is widened as above, with its sample-line test.

**`tests/base.test.sh`** gets the `testFiles` cases. They use the existing codegraph stub, which echoes the diff, and a `testCommand` that is a recording stub: it only logs its arguments and is never `tests/run.sh`, so a regression cannot fork-bomb.

- (a) `tests/run.sh`, `tests/lib.sh` and `tests/a.test.sh` changed, with `testFiles` `\.test\.sh$`: the stub got `tests/a.test.sh` alone, and the output names the other two as left out.
- (b) only `tests/lib.sh` changed: the stub was never called, the "no affected test files" message is printed, and the exit status is 0.
- (c) `testFiles` `(`: a non-zero exit, and the stub was never called.

Cases 4 and 14 stay as they are and prove the absent key.

### README (2026-12-14)

The paragraph at README.md:175 is rewritten to say:

- the suite never deletes a `HOME`: a case that needs a fresh one gets a new empty dir in its sandbox, and the old one goes when the sandbox does;
- every directory the harness deletes goes through `safe_rm` (`tests/safe-rm.sh`). It resolves symlinks and refuses:
  - `/`;
  - the real `HOME` and every directory above it;
  - anything outside the run's temp root;
  - any directory without the run's `.orca-test-dir` marker;
- each test file gets its own temp root with `HOME` inside it, and `temp_dir` stops the file unless `mktemp -d` gave a directory under that root;
- a TERM, HUP or INT to `tests/run.sh` stops the running file's whole process group before the temp root is removed;
- `tests/run.sh` runs only `*.test.sh` files;
- run the suite only through `tests/run.sh`, `orca-lc test-affected` or `orca-lc gate`, and never set `TMPDIR`, `ORCA_TEST_TMP` or any other `ORCA_TEST_*` by hand.

## Overlaps

- **PR #342 (ORCA-340):**
  - adds a parallel runner to `tests/run.sh` (`ORCA_TEST_JOBS`) and `run_case` to `lib.sh`;
  - rewrites `one()` into `one_body` plus `run_case`;
  - adds `tests/run.test.sh`.

  It rebases onto the move to `install-lib.sh`, and must keep one process group per file and the stop before cleanup.
- **PR #296:**
  - adds a per-file timeout to `tests/run.sh`, using `set -m` and `</dev/null`;
  - traps INT and TERM but not HUP;
  - adds `tests/run.test.sh`.

  A timeout kill is exactly what triggers this bug. Its rebase keeps the per-file group, the stop before cleanup and HUP.
- **PR #325 (ORCA-302):** `lib.sh` env clearing, which keeps `ORCA_TEST_*`. It touches the lines next to the start check.
- **README line 173:** all three PRs edit it. The new paragraph goes after it, so the conflict is only one of adjacent lines.
- **Shared test file:** neither PR's `tests/run.test.sh` is touched; the regression tests live in `temp-safety.test.sh` (Q4).
- **Since 2026-12-14, #342 and #296 also:**
  - rebase onto run.sh's `safe_rm`, marker and token. #342's `run_case`, and any per-job dir it makes, deletes only through `safe_rm`, with the job dir marked;
  - name every fixture file their `tests/run.test.sh` passes to run.sh with a `.test.sh` ending. run.sh now FAILs any other name.
- **`bin/orca-lc`:** `cmd_test_affected`, `init_defaults` and the help text join the diff (`testFiles`). Open PRs that touch `init_defaults` or orca.example.json rebase onto the new key.

## Decisions

- When a temp step fails, the whole test file stops. This covers `mktemp` failing or giving an empty or non-directory result, a sandbox that cannot be built, and a failed HOME check. run.sh runs each file as its own process group, and the helper TERMs that group, which works inside `$(new_repo)` and `$(stale_repo)` too — user (Q1, recommended, accepted).
- `sandbox`, `one`, `both`, `wrap`, `stub`, `guard`, `inst` and the HOME helper move, with what they need, to a sourced `tests/install-lib.sh`, which `install.test.sh` and the regression fixture both source. #342 rebases onto the move — user (Q2, recommended, accepted).
- Regression fixtures are contained. They run through a nested `tests/run.sh` under the test's own TMPDIR. PATH holds only recording stubs, `rm` first, plus `mkdir`, `git`, `cp`, `ln` and `chmod`. `wrap` and `stub` are redefined to record. The sandbox cases use link mode. The tests also run as root — user (Q3, recommended, accepted).
- One new `tests/temp-safety.test.sh` holds both regression tests: the runner test loops over TERM, HUP and INT, and one case covers a temp failure inside `$(new_repo)`. This avoids the add/add conflict on `tests/run.test.sh` with #296 and #342 — user (Q4, recommended, accepted).
- `reset_home` replaces the 15 `rm -rf "$HOME"` sites only. It refuses and stops the file unless `HOME` is non-empty and under `$d`, and `$d` is under `$ORCA_TEST_TMP` and still a directory. Lines :210 (`$d/cfg`), :653, :655 and :845 keep their own removals — user (Q5, recommended, accepted). (Superseded 2026-12-14 in part: the checks stay, but `reset_home` makes a new home instead of `rm -rf`; see handoff decision 1 below.)
- A short new paragraph in README Contributing, after line 173, says the suite deletes and recreates its sandbox HOME and what guards the real one — user (Q6, recommended, accepted). (Superseded 2026-12-14: the paragraph says the suite never deletes a HOME; see "README (2026-12-14)".)
- `skip_specs: true`: no spec delta — user (Q7, recommended, accepted).
- run.sh checks its own `mktemp -d`. On failure it prints `run.sh: mktemp -d failed` on stderr and exits 1 before any file runs — user (readback 1, confirmed via the orchestrator).
- run.sh runs each file in its own process group with stdin from `/dev/null`. On TERM, HUP or INT it TERMs the file's group, KILLs it after 10s if anything is left, waits until it is gone, then removes `$root` and exits 128+signal — user (readback 2, confirmed via the orchestrator).
- lib.sh refuses to start (FAIL line, exit 1) unless `$TMPDIR` is an existing directory — user (readback 3, confirmed via the orchestrator).
- The helper is `temp_dir <var>` in lib.sh. It assigns by name with `printf -v`, checks the result is non-empty, a directory and under `$ORCA_TEST_TMP`, and otherwise stops the file. It is used at every test site, in `new_repo` and in `sandbox` — user (readback 4, confirmed via the orchestrator).
- `sandbox`'s HOME check is part of building the sandbox and stops the file. `guard` also rejects an empty `$d` and ends the case with a FAIL — user (readback 5, confirmed via the orchestrator).
- The change path is `openspec/changes/orca-347-test-temp-safety` — user (readback 6, confirmed via the orchestrator).
- run.sh also stops a finished file's leftover group before it removes that file's temp dir, so a background child the file left can never outlive its temp dir — propose, following Q1.
- Case 5 uses a `mktemp` result outside the fixture's root but inside the test's TMPDIR, not an empty one. An empty `$d` would point `new_repo`'s two redirects at `/repo`, which a regression running as root could write — propose, narrowing Q4 to keep Q3's containment.
- Case 7 checks the tree, so a new unchecked `$(mktemp` or bare `rm -rf "$HOME"` fails the suite — propose, enforcing the issue's Done-when items 3 and 5. (Widened 2026-12-14 by handoff decision 5: no `rm` of a whole HOME at all, and no harness `rm` of a variable path outside `safe_rm`.)
- The move to `install-lib.sh` lands verbatim in its own commit before any behaviour change, so the review and #342's rebase see a pure move — propose.
- `install.sh`'s unchecked `mktemp` calls (:106, :213, :235, :471) stay out of scope. They are product code, not the suite, and go to the orchestrator as a follow-up — propose.

### 2026-12-14: extra safety

The user's goal: make the suite extra safe, so that it never deletes a critical HOME. The decisions came in the handoff of 2026-12-14, then a grilling round the same day. The user answered every question with the recommended option and accepted the six points propose had said it would decide.

- `HOME` stays the variable exported to install.sh; the test-owned name is `SANDBOX_HOME`. `reset_home` makes a fresh empty home dir inside the sandbox, points `SANDBOX_HOME`, `HOME`, `C` and `M` at it, and leaves the old dir for the sandbox's cleanup. No test code runs `rm` on `"$HOME"` or `"$SANDBOX_HOME"`. This supersedes `rm -rf "$HOME"; mkdir -p "$HOME"` and an earlier decision to delete `$SANDBOX_HOME` — user (2026-12-14, handoff decision 1).
- Every harness delete goes through one guarded `safe_rm`: `one()`'s trap, run.sh's `rm -rf "$root/$total"` and `rm -rf "$root"`, the `links_ok` probe, and any other harness `rm -rf` of a variable path.
  - It resolves the real path, following symlinks.
  - It refuses `/`, the real HOME, every dir above it, and anything not strictly inside the runner's temp root (also resolved).
  - run.sh records the real HOME before lib.sh overrides it.
  - A refusal prints why and stops the file; for run.sh's root it refuses and exits non-zero.

  — user (2026-12-14, handoff decision 2).
- `sandbox` writes a marker file holding a random token into each sandbox dir, and run.sh does the same in its root. `safe_rm` refuses any directory without the matching marker — user (2026-12-14, handoff decision 3).
- The `test-affected` fork bomb is fixed in this change. A test proves, with the runner stubbed, that a non-test file never reaches `tests/run.sh`. `bin/orca-lc` is then in the diff, so the `applyChecks` entry applies: README tables, orca.example.json and `orca-lc help` — user (2026-12-14, handoff decision 4).
- Case 7 widens:
  - no `rm` of any kind on `"$HOME"` or `"$SANDBOX_HOME"` under `tests/`;
  - no harness `rm -rf "$<var>"` outside `safe_rm`;
  - every existing allow-list entry stays as narrow as now.

  — user (2026-12-14, handoff decision 5).
- Until the fork-bomb fix lands, nobody runs `orca-lc test-affected` on this branch, and every test run before it is the gate only (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`, because of #259). That is why tasks group 9 starts with it — user (2026-12-14, handoff binding constraint).
- A new optional config key, `testFiles`: a regex on the repo-relative path. `test-affected` passes only the files it matches, names the ones it left out, and says so when nothing is left. An absent key keeps today's behaviour. README, orca.example.json and `init_defaults` gain the key. `tests/run.sh` also refuses any argument whose name does not end in `.test.sh`: a FAIL line, and the file is never sourced — user (2026-12-14 grilling Q1, recommended, accepted).
- `sandbox` deletes none of the clone's dirs: one `mv` puts `bin`, `hooks`, `skills` and `agents` into `$d/clone-dirs/`. `$d`'s cleanup takes them, and the clone ends up exactly as today — user (2026-12-14 grilling Q2, recommended, accepted).
- The `links_ok` probe drops its `rm -rf "$_p"`; `$_p` goes with the file's temp dir — user (2026-12-14 grilling Q3, recommended, accepted).
- `guard`, which runs before every `inst`, also refuses unless HOME resolves under `$d` and is neither the real HOME nor a dir above it — user (2026-12-14 grilling Q4, recommended, accepted).
- The tree check flags an `rm` (any flags) whose argument is the home itself or everything in it: `$HOME` or `${HOME}`, quoted or not, optionally followed by `/`, `/.` or `/*`, and the same for `SANDBOX_HOME`. A path below the home passes; init.test.sh's `rm "$HOME/.claude.json"` removes a fixture file. The pattern gets its own sample-line test — user (2026-12-14 grilling Q5, recommended, accepted).
- `safe_rm` lives in a new `tests/safe-rm.sh`, which run.sh and lib.sh source. run.sh cannot source lib.sh, which needs `ORCA_TEST_TMP` and makes HOME when sourced — user (2026-12-14, accepted via the orchestrator).
- The env names are `ORCA_TEST_REAL_HOME`, `ORCA_TEST_ROOT` and `ORCA_TEST_TOKEN`, so #325's clearing of `ORCA_*` keeps them — user (2026-12-14, accepted via the orchestrator).
- The marker is `.orca-test-dir`, holding a per-run token from `/dev/urandom`. It goes in run.sh's root, each per-file dir and each sandbox `$d`, never inside a HOME — user (2026-12-14, accepted via the orchestrator).
- run.sh's root must lie strictly inside the resolved `${TMPDIR:-/tmp}`. Any refusal in run.sh keeps `$root` and exits 1 — user (2026-12-14, accepted via the orchestrator).
- `reset_home` makes `$d/home.<n>` and calls one `point_home` that sets `SANDBOX_HOME`, `HOME`, `C` and `M`. `sandbox` uses `point_home` too, and lib.sh sets `SANDBOX_HOME` for every file — user (2026-12-14, accepted via the orchestrator).
- The cases' own fixture `rm`s stay outside `safe_rm` — user (2026-12-14, accepted via the orchestrator).
- The run.sh refusal comes first in group 9, ahead of `testFiles`. The `orca-lc` on PATH is the installed stable copy, so on this branch only run.sh's refusal stops the fork bomb — propose, following handoff decision 4.
- run.sh also checks the name of each file's real path, so a `*.test.sh` symlink to a non-test file is refused — propose, following Q1.
- `safe_rm` returns 0 for a path that does not exist, refuses an argument that is itself a symlink, and refuses a marker that is a symlink — propose, following handoff decisions 2 and 3.
- `ORCA_TEST_REAL_HOME` is always run.sh's own HOME and overwrites any inherited value. A nested run.sh therefore records the outer sandbox HOME, and containment protects the real one there — propose, following the sixth accepted point.
- The harness rule in case 7 covers any `rm` with a `$` in its arguments, not only `rm -rf "$<var>"`, so `rm -r` and `rm -f` cannot slip past it — propose, following handoff decision 5.
- The new regression cases (task 9.4) are written and seen failing before their fixes, as the first cases were — propose, following the first round's order.
- `init` writes `testFiles: ""` (absent behaviour), as it writes `testCommand: ""`. The example file carries the vitest pattern next to its vitest runner — propose, following Q1.
- `orca-lc evidence` stays as it is: it runs nothing — propose.
- Follow-up outside the diff, for the orchestrator: set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`, which is untracked (the shared dir) — user (2026-12-14, via the orchestrator).

## Risks

- **`set -m` portability.** `run_gate` already relies on `set -m` and group kills on Linux, macOS bash 3.2 and Git Bash. bash ≥3.1 has `printf -v`.
- **stdin.** Test files now read stdin from `/dev/null`. Under `orca-lc gate` they already did; only a bare `tests/run.sh` at a terminal changes.
- **TERM ignored.** A test that ignores TERM delays a stop by up to 10s, then gets KILLed. No test traps TERM, HUP or INT today.
- **Processes outside the group.** The group kill does not reach processes that left the group: a `setsid`, or `orca-lc gate`'s own `set -m` group inside gate tests. `run_gate`'s trap forwards to its group, and the `setsid` tests clean up after themselves.
- **Outside run.sh.** `stop_file` falls back to `exit` when the file is not its own group, so a stop inside `$(...)` would then end only the substitution. lib.sh already refuses to start without run.sh's `ORCA_TEST_TMP`.
- **Rebase cost.** #342 rebases onto the move and onto run.sh's process-group logic, and #296 onto the signal handling.
- **Not-a-test noise until the follow-up.** Until Orca's `.orca/config.json` sets `testFiles` and the installed `orca-lc` carries it, `test-affected` on Orca passes the harness files to run.sh. run.sh FAILs each as `not a test file`, and the run exits 1 even when every real test passes. Read the per-file lines. The gate is unaffected: it runs run.sh with no arguments.
- **Resolving TMPDIR.** On macOS `/tmp` and `$TMPDIR` are symlinks (`/private/...`), and Git Bash maps paths. Every comparison uses `pwd -P` results on both sides, so the resolved root still lies under the resolved base. A system where `pwd -P` and `mktemp -d` disagree after resolving makes run.sh refuse to start, which is safe.
- **The tree check is a pattern, not a proof.** `find -delete`, `xargs rm`, `eval` or an `rm` built in a variable escape it. `safe_rm`, the markers, `guard` and the containment are the real protection; the check only stops the plain regressions.
- **A missing marker stops a file.** A `sandbox` that fails to write its marker stops the file, and a marker lost mid-case makes `one()`'s cleanup refuse and stop it too. That is a loud failure that leaves a temp dir behind, never a delete.
- **#342's job dirs.** A parallel runner that deletes its job dirs with a bare `rm` would fail case 7. #342 must use `safe_rm` and mark each job dir.
