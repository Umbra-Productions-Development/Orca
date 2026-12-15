This is the design as built, amended after the two rounds of PR #350's local review (2026-12-14). It describes one current design: where a later decision replaced an earlier one, only the current form appears below, and "Decisions" at the end keeps the history. Line numbers marked "base" are this change's base branch, the lines issue #347 cites. The others are this branch's as of 2026-12-14.

## Goal and rules

Issue #347: `tests/install.test.sh` ran `rm -rf /home` when a test file outlived its temp root and `mktemp -d` came back empty. On 2026-12-14 the user set the goal: the suite never deletes a critical HOME, whatever else goes wrong. Four rules follow from it:

- No test code deletes a HOME. A HOME reset makes a new dir and points at it.
- Every harness delete goes through one guarded `safe_rm`.
- `safe_rm` deletes only a directory that carries this run's marker.
- Neither `orca-lc test-affected` nor `tests/run.sh` runs a file that is not a test. This ends the fork bomb.

Under those rules sit the first round's fixes. A lost or bad temp dir stops the test file. A signal to the runner stops the running file before its temp root goes.

"Harness" means the files under `tests/` whose names do not end in `.test.sh`: `run.sh`, `lib.sh`, `install-lib.sh` and `safe-rm.sh`. "Case code" means the `*.test.sh` files.

## Runner (`tests/run.sh`)

### Marker, token and the run's env

Before it makes its root, run.sh does these, in order. Each failure prints its line on stderr and exits 1.

1. It sources `safe-rm.sh`.
2. `ORCA_TEST_REAL_HOME` is run.sh's own `HOME`, resolved through `resolve_dir`.
   - It is always run.sh's own: an inherited value is overwritten, so a caller cannot point it elsewhere.
   - An empty `HOME`, or one that does not resolve, gives `run.sh: HOME is not an existing directory`.
   - A nested run.sh records the outer file's sandbox HOME. Containment keeps the real HOME safe there: the nested root sits inside the outer one.
3. `ORCA_TEST_TOKEN` is 16 bytes of `/dev/urandom` as 32 hex characters, from `od -An -N16 -tx1 /dev/urandom | tr -d ' \n'`. Anything else gives `run.sh: cannot make a run token`. A nested run.sh makes its own token.
4. `base` is `${TMPDIR:-/tmp}`, resolved. When it does not resolve, run.sh prints `run.sh: TMPDIR is not an existing directory: <dir>`.

`ORCA_TEST_ROOT`, the resolved root, follows once the root is made. All three names are exported to every test file next to `ORCA_TEST_TMP`. The `ORCA_TEST_` prefix keeps them through PR #325, which clears every other exported `ORCA_*` in lib.sh.

**Marker.** The marker is `.orca-test-dir`: the token and a newline, written with `printf >`. Who writes it, and what a failed write does:

| Written by | Into | When | A failed write |
|---|---|---|---|
| run.sh | `$root` | right after the root check, before the EXIT trap | `run.sh: cannot mark <root>`, exit 1; the root is left |
| run.sh | each `$root/<n>` | right after its `mkdir` | `keep_root` (see "Temp root") |
| `sandbox` | `$d` | right after `temp_dir d` | `stop_file` |

- The marker never goes into a HOME. install.test.sh's exact listing of `$HOME` and its snapshots therefore see nothing new.
- `temp_dir` marks nothing. Most of its dirs go with the file's dir, but some are deleted one by one:
  - the sandbox `$d`, which `sandbox` marks and `one()`'s trap deletes through `safe_rm`;
  - case code's own fixtures, such as handoff.test.sh's `rm -rf "$nf"` (:60 and :100). See "Harness deletes".

### Temp root

- run.sh runs `root=$(mktemp -d)` and checks the result:
  - it is non-empty, a directory, and resolves; otherwise `run.sh: mktemp -d failed`;
  - its resolved path lies strictly under `base`; otherwise `run.sh: mktemp -d gave a dir outside <base>: <root>`.

  Each failure exits 1 before the EXIT trap is set and before any file runs.
- From there on, `root` is the resolved path, exported as `ORCA_TEST_ROOT`.
- run.sh marks the root (table above).
- `keep_root` prints `run.sh: kept <root>` on stderr, clears the EXIT trap and exits 1. A refused delete in run.sh ends in it, and so does a stop that gives up (see "Stopping a file"). Nothing more runs, and nothing is deleted.
- The EXIT trap runs `safe_rm "$root" "$base" || keep_root`.

### Only test files

run.sh checks each named file before `bash -n`, and never sources one that fails the check. See "The fork bomb".

### One process group per file

For each file, run.sh makes `$root/<n>` and marks it. It then starts the file the way `run_gate` in `bin/orca-lc` starts the gate:

- `set -m`
- `ORCA_TEST_TMP="$root/<n>" bash -c '…' … </dev/null &`
- `pid=$!`
- `set +m`
- `wait "$pid"`, with its stderr dropped so bash's job-status line for a killed file stays out of the output.

This gives three things:

- The file's shell leads its own process group, so the group id is its pid, which is `$$` inside the file. Every case subshell, every `$(...)` and every child the file starts is in that group, unless it moves itself out.
- The file starts with INT at its default. A job started without `set -m` ignores INT, and so do its children.
- stdin is `/dev/null`, so a file in a background group never stops on a terminal read. `run_gate` already gives `run.sh` `/dev/null`.

After the file's shell exits:

1. If its group still has members, `stop_running` runs (below).
2. `pid` is cleared.
3. `safe_rm "$root/<n>" || keep_root`.
4. Without `$root/<n>.ok`, run.sh prints `  FAIL: failed asserts, or exited before its end`.

### Stopping a file

`stop_running` does this, in order:

1. It TERMs the group: `kill -TERM -- "-$pid"`.
2. It polls `kill -0 -- "-$pid"` every 0.1s.
3. After 100 polls (10s), it KILLs the group if anything is left.
4. After 100 more polls (10s after the KILL), it gives up if anything is still left. It prints `run.sh: gave up on process group <pid>: still there 10s after KILL` on stderr, then calls `keep_root`. The root and every file's dir stay, and run.sh exits 1.
5. Once the group is gone, it waits for the file's shell, with stderr dropped, and clears `pid`.

Polling also reaps the file's shell, because each `sleep`'s exit runs bash's reaping. `pid` is cleared only once the group is gone, so a later signal can never hit a group id that has since been reused.

**Why the wait after the KILL stops at 10s.**

- A KILL cannot be caught, blocked or ignored. On a sound system a KILLed group is gone in well under a second. A member still there 10s later is stuck: in uninterruptible sleep (D state), or a zombie nobody reaps. More waiting does not end it, and without a limit run.sh would poll forever.
- 10s leaves a wide margin for a loaded machine, or for slow process teardown on macOS and Git Bash.
- It is the TERM grace's limit again, counted the same way: 100 polls of 0.1s. The routine has one number.
- The TERM grace and this limit come to 20s. That is inside the 30s `orca-lc gate` leaves run.sh between its timeout's TERM and its KILL (`timeout --kill-after=30s` in `run_gate`). So a gate that times out on a stuck group still prints which group run.sh gave up on, and that it kept its root, before the KILL could end run.sh silently.

The stuck process stays where it is; run.sh cannot end it. Keeping the root means nothing is deleted under a process that may still run in it.

Two things run `stop_running`:

- **Signals.** `trap … TERM HUP INT`. The handler first ignores further signals, then:
  - runs `stop_running` if a file is running;
  - exits 128+signal: TERM 143, HUP 129, INT 130. A stop that gave up has already exited 1 through `keep_root`, like every refusal in run.sh;
  - the EXIT trap removes `$root` only after that.

  The handler is needed because a signal reaches the file's group only when it is sent there:
  - a tool killing the command sends TERM to run.sh's pid or group;
  - a closing terminal's HUP and Ctrl-C's INT go to the foreground group.
- **Leftovers.** A file's shell may exit, normally or not, while its group still has members: a background child the file left behind. `stop_running` then runs before `safe_rm "$root/<n>"`.

What a stop leaves depends on which path ran it:

- **A leftover stop.** The file's shell has already exited, so the file keeps its own result. It passed if it wrote `$root/<n>.ok`; otherwise run.sh prints its `FAIL: failed asserts, or exited before its end` line. A child left running does not fail a file whose asserts passed.
- **A signal.** run.sh exits 128+signal right after the stop. It prints no FAIL line and no `N/M test files passed` summary.
- **A stop that gives up.** `keep_root` exits 1, again with no FAIL line and no summary.

A file that ends itself through `stop_file` is different: its shell dies before it can write `.ok`, so it gets the FAIL line.

## `safe_rm` (`tests/safe-rm.sh`)

`safe_rm` lives in `tests/safe-rm.sh`. Both `run.sh` and `lib.sh` source it, so there is one definition. The name has no `.test.sh` ending, so run.sh never runs it as a test. run.sh cannot source lib.sh instead: lib.sh needs `ORCA_TEST_TMP`, and when sourced it makes `HOME`, `bin/` and stubs.

The file holds two functions:

- **`resolve_dir <var> <dir>`** assigns `<dir>`'s real path to `<var>` with `printf -v`.
  - It resolves with `cd -P -- <dir> && pwd -P` in a subshell, so every symlink is followed.
  - `CDPATH` is cleared so `cd` prints nothing, and a trailing `x` keeps a name that ends in a newline whole.
  - It returns 1, leaving `<var>` as it was, when `<dir>` is empty or not a directory.
  - Its locals carry a `_resolve_dir_` prefix, as `temp_dir`'s do.
  - run.sh and `guard` use it too.
- **`safe_rm <dir> [<base>]`** deletes `<dir>` only when every check below holds. `<base>` defaults to `ORCA_TEST_ROOT`.

`safe_rm` makes its checks in this order, all before any `rm`. The first that fails gives the reason:

1. These are non-empty:
   - `<dir>` (`no path given`);
   - `<base>` (`no base given` when passed empty, `no base: ORCA_TEST_ROOT is empty` when defaulted);
   - `ORCA_TEST_TOKEN` (`ORCA_TEST_TOKEN is empty`);
   - `ORCA_TEST_REAL_HOME` (`ORCA_TEST_REAL_HOME is empty`).
2. `<dir>`, with its trailing slashes dropped, is not a symlink (`is a symlink`). Dropping them first means a link named `link/` is still seen as a link.
3. A path that does not exist at all is already gone: `safe_rm` returns 0 and deletes nothing.
4. `<dir>`, `<base>` and `ORCA_TEST_REAL_HOME` each resolve through `resolve_dir`. The reasons are `is not a directory`, `its base is not a directory: <base>` and `the real HOME is not a directory: <home>`.
5. The resolved dir is not `/` (`is /`).
6. It lies strictly under the resolved `<base>` (`is not strictly under <base>`).
7. It is not the resolved real HOME (`is the real HOME`), and the real HOME does not lie under it (`holds the real HOME`).
8. Its marker passes four checks:
   - `<dir>/.orca-test-dir` is not a symlink (`its .orca-test-dir is a symlink`);
   - it exists (`has no .orca-test-dir marker`);
   - it is a regular file (`its .orca-test-dir is not a regular file`);
   - its first line (`read -r <`) is exactly `ORCA_TEST_TOKEN` (`its .orca-test-dir holds another token`).

Then it runs `rm -rf -- <resolved dir>` and returns rm's status.

**Why "strictly under the base" comes before the real-HOME checks.** Both checks refuse, and every check still runs before any `rm`. The order only picks the reason printed when a dir fails both. Case 9 puts its fake real HOME inside its root, so the root itself both holds the real HOME and is not strictly under its base. With this order, the root's call pins `is not strictly under`, which proves the root-equals-base edge. The other order would print `holds the real HOME` and hide that edge.

A refusal prints `safe_rm: refused <dir>: <reason>` on stderr and returns 1. `safe_rm` never stops anything itself; each caller decides what a refusal does (see "Harness deletes").

Apart from `rm`, it uses builtins only: `cd -P`, `pwd -P`, `[`, `read` and `case`. It calls `rm` by its bare name, so a recording stub first on PATH intercepts it. That is how the regression fixtures can run it with a PATH of stubs alone.

## `stop_file` and `temp_dir` (`tests/lib.sh`)

### lib.sh start checks

Right after setting `TMPDIR` from `ORCA_TEST_TMP`, lib.sh:

1. refuses to start unless `$TMPDIR` is an existing directory: it prints `  FAIL: lib.sh: TMPDIR is not an existing directory: <dir>` and exits 1;
2. sources `safe-rm.sh`;
3. refuses to start unless `ORCA_TEST_REAL_HOME`, `ORCA_TEST_ROOT` and `ORCA_TEST_TOKEN` are non-empty: it prints `  FAIL: lib.sh: <name> is not set; tests/run.sh sets it` and exits 1;
4. sets `SANDBOX_HOME=$TMPDIR/home`, exports `HOME=$SANDBOX_HOME` and makes it. install-keep.test.sh's start check (`"$HOME" = "$ORCA_TEST_TMP/home"`) holds as before.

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

- 43 `$(new_repo)` calls in 23 files, not counting temp-safety.test.sh, which names it in a fixture and comments;
- base.test.sh's `stale_repo`;
- init.test.sh's `fresh`.

Its own locals carry a `_temp_dir_` prefix so `printf -v` never lands in one of them. Apart from `mktemp` it uses builtins only.

### Call sites

The base had 30 `$(mktemp -d)` calls in 16 files:

- `run.sh`'s root keeps its own check (see "Temp root").
- The other 29 go through `temp_dir`. Their base lines:
  - lib.sh `new_repo` (:29);
  - the `links_ok` probe and `sandbox` (install.test.sh :9 and :22, now in install-lib.sh);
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

| Base | Now |
|---|---|
| `x=$(mktemp -d)` | `temp_dir x` |
| `c=$(mktemp -d)/clone` | `temp_dir c; c=$c/clone` |
| `local c; c=$(mktemp -d)` | `local c; temp_dir c` |
| `export GH_STUB; GH_STUB=$(mktemp -d)` | `export GH_STUB; temp_dir GH_STUB` |

The `rm -rf "$r/.orca"` lines in init.test.sh and the `rm -rf "$sk/…"` lines in the install-keep and install-config-dir tests need no change: their variables come from `temp_dir` or a sandbox that `temp_dir` built.

## Sandbox, guard and `reset_home` (`tests/install-lib.sh`)

### The move

Everything below moved from `install.test.sh` to a sourced `tests/install-lib.sh`, verbatim and in a commit of its own, before any behaviour change:

- `INSTALL_CMDS`;
- the `links_ok` probe;
- `wrap`, `stub`, `sandbox`, `guard`, `inst`, `one` and `both`;
- `h` and `no_generic`, only if something that moves calls them.

`install.test.sh` sources it with `. "$ORCA_SRC/tests/install-lib.sh"`. Case helpers such as `snapshot`, `put` and `seed_settings` stay in `install.test.sh`. The name has no `.test.sh` ending, so run.sh never runs the file as a test.

### `sandbox`

In order:

1. Link mode without symlinks prints SKIP and returns 1, which `one()` turns into `exit 0`. `sandbox` returns 1 for that reason only.
2. `temp_dir d`, then the marker into `$d` (a failed write: `stop_file "sandbox: cannot mark $d"`).
3. `mkdir -p "$d/bin" "$d/home"`.
4. `point_home "$d/home"`, and `reset_home`'s count starts again.
5. The wraps and stubs in `$d/bin`.
6. `git clone` into `$d/src`.
7. The clone's committed `bin`, `hooks`, `skills` and `agents` make way for the checkout's own. `mkdir "$d/clone-dirs"`, then one `mv` of the four into it. They are never deleted: `$d`'s removal takes them, and the clone ends up as before.
8. `cp -R` of the checkout's `install.sh`, `bin`, `hooks`, `skills` and `agents` into `$d/src/`, then `SRC=$d/src`.
9. The HOME check: `case $HOME in "$d"/?*) ;; *) stop_file …;; esac`.

Each of steps 3, 6, 7 and 8 stops the file through `stop_file` when it fails.

### `guard`

`guard` runs before every `inst`. `install.sh --uninstall` deletes Orca's files under HOME, and some cases rerun `inst` with `HOME=$sp` (t_home_spelling, t_home_spelling_uninst). It fails the case and exits its subshell with a non-zero status unless all of these hold:

- `$d` is non-empty;
- `CLAUDE_CONFIG_DIR`, when set, lies under `"$d"/?*`;
- `$d`, `ORCA_TEST_REAL_HOME` and `HOME` each resolve through `resolve_dir`;
- the resolved HOME is not the resolved real HOME;
- it is not a dir above the real HOME;
- it lies strictly under the resolved `$d`.

Resolving accepts the `$H/` spelling. `inst` is never called inside `$(...)` or a pipeline (base lines 314 and 367 feed it with `< <(...)`), so `guard`'s exit ends the case.

### `SANDBOX_HOME`, `point_home` and `reset_home`

- `SANDBOX_HOME` is the test-owned name for the sandbox HOME. `HOME` stays the variable install.sh and orca-lc read, and case code keeps using `$HOME`.
- **lib.sh** sets `SANDBOX_HOME=$TMPDIR/home` and `export HOME=$SANDBOX_HOME` for every file.
- **`point_home <dir>`** sets:
  - `SANDBOX_HOME=<dir>`;
  - `export HOME=$SANDBOX_HOME`;
  - `C=$HOME/.claude`;
  - `M=$HOME/.local/state/orca/install.manifest`.

  `sandbox` calls it for `$d/home`.
- **`reset_home`** gives a case a new, empty HOME, in three steps:
  1. It stops the file through `stop_file` unless:
     - `ORCA_TEST_TMP` is set;
     - `$d` is non-empty, still a directory, and lies under `"$ORCA_TEST_TMP"/?*`;
     - `SANDBOX_HOME` lies under `"$d"/?*`.
  2. It makes the next `$d/home.<n>`, with n counting from 1 in the case's shell. It uses `mkdir` without `-p`, so a path that already exists stops the file.
  3. It runs `point_home "$d/home.<n>"`.

  It deletes nothing. The old home stays in `$d` until `one()`'s `safe_rm "$d"`.

  It must run in the case's own shell to re-point the variables. All 15 sites do: none is inside `$(...)`. None is in a case that sets its own `C` or `M`: t_orca_dirs_cfg and t_orca_dirs_xdg call no reset.

  No case carries an old HOME path across a reset:
  - each reads `$HOME`, `$C` and `$M` again after it;
  - every `snapshot "$HOME"` taken before a reset is compared before it;
  - `snapshot` lists relative paths.

It replaced the 15 `rm -rf "$HOME"` sites in install.test.sh:

| Base line | Base | Now |
|---|---|---|
| :210 | `rm -rf "$HOME" "$d/cfg"; mkdir "$HOME"` | `reset_home; rm -rf "$d/cfg"` |
| :312, :702, :786, :791, :809, :828, :844, :909 | `rm -rf "$HOME"; mkdir "$HOME"` | `reset_home` |
| :371, :785, :789, :799, :827, :883 | `rm -rf "$HOME"; mkdir -p "$C…"` | `reset_home; mkdir -p "$C…"` |

These stay as they are, since everything above them comes from a checked sandbox:

- `rm -rf "$T"` (base :653 and :655), where `T` is `$C/skills/<name>`;
- `rm -rf "$C/skills"` (base :845).

### `one()` and the `links_ok` probe

- `one()` runs a case in a subshell with its own sandbox. Its `trap 'safe_rm "$d" || stop_file "one: kept the sandbox $d"' EXIT` is set only after `sandbox` succeeds, so by then `$d` came from `temp_dir` and is marked.
- The `links_ok` probe uses `temp_dir _p` and deletes nothing: `$_p` goes with the file's dir.

### Harness deletes

Every delete the harness makes, and what it is now. Before #347 each was an `rm -rf`.

| What | Now |
|---|---|
| run.sh's root, in its EXIT trap | `safe_rm "$root" "$base" \|\| keep_root` |
| each file's dir `$root/<n>`, after the file | `safe_rm "$root/$total" \|\| keep_root` |
| a case's sandbox `$d`, in `one()`'s EXIT trap | `safe_rm "$d" \|\| stop_file "one: kept the sandbox $d"` |
| the `links_ok` probe's `$_p` | no delete: it goes with the file's dir |
| the clone's `bin`, `hooks`, `skills` and `agents` in `sandbox` | no delete: one `mv` into `$d/clone-dirs/` |
| the old HOME in `reset_home` | no delete: a new home dir |

The cases' own removals stay as they are, outside `safe_rm`. Among them:

- `rm -rf "$d/cfg"`, `"$T"` and `"$C/skills"` in install.test.sh;
- `"$r/.orca"` and `rm "$HOME/.claude.json"` in init.test.sh;
- `"$sk/…"` in install-keep.test.sh and install-config-dir.test.sh;
- `rm -rf "$nf"` in handoff.test.sh (:60 and :100), a dir from `temp_dir`.

Each deletes a fixture inside a dir the harness built and checked, and none names a HOME whole. Case 7 keeps it that way.

## The fork bomb

How it happened:

- `cmd_test_affected` in `bin/orca-lc` passed every path `codegraph affected` prints to `testCommand`.
- codegraph counts `tests/lib.sh` and `tests/run.sh` as affected test files.
- Orca's `testCommand` is `bash tests/run.sh`, which sources each file it is given.
- Given `run.sh` itself, run.sh recursed about 8,300 levels on this branch. A failed fork also left `$(mktemp -d)` empty.

Two fixes; either one alone stops it.

**`tests/run.sh` refuses a file that is not a test.** It checks every named file first, before `bash -n` and before sourcing:

- The name must end in `.test.sh`.
- The name of its real path (`realpath`) must end in `.test.sh` too. That catches a `x.test.sh` link to `run.sh`.

Otherwise run.sh prints `  FAIL: not a test file: <path>`, counts the file as failed and never sources it. The default glob, `"$here"/*.test.sh`, already meets the check.

This is the fix that protects this branch. The `orca-lc` on PATH is the installed stable copy, not this branch's `bin/orca-lc`. So `testFiles` reaches this branch only once the change is merged and installed and Orca's config sets the key.

**`testFiles`, a new optional config key.** It is a regex, matched with `grep -E` (as `testGlob` is), against each repo-relative path `codegraph affected` prints.

- **Set:** `test-affected` passes only the matching paths to `testCommand`.
  - When any were left out, it prints `orca-lc: left out, not matching testFiles: <paths>` before the run.
  - When none is left, it prints `orca-lc: no affected test files` and the left-out line, runs nothing, and exits 0.
- **Absent or empty:** the old behaviour; every path passes.
- **Invalid regex** (grep exits 2): `die "testFiles is not a valid regex: <re>"`, and nothing runs.

Why a key rather than a hard-coded `*.test.sh`: `test-affected` serves every project, and vitest, jest and pytest projects name their tests differently. A hard-coded filter would make it run nothing there, and would break base.test.sh cases 4 and 14.

What the key touches. `bin/orca-lc` is in the diff, so the `applyChecks` entry for it is live:

- `bin/orca-lc`:
  - `cmd_test_affected`.
  - `init_defaults` gains `testFiles: ""` right after `testCommand`. init.test.sh case 1 asserts the example's key order.
  - The help line for `test-affected` names `testFiles`.
- `orca.example.json`: `"testFiles": "\\.test\\.tsx?$"` after `testCommand`, matching the example's vitest runner.
- `README.md` config table:
  - a `testFiles` row after `testCommand`, saying how it differs from `testGlob`: `testFiles` filters what test-affected runs and matches a repo-relative path; `testGlob` drives the test lock and matches an absolute path;
  - the `testCommand` row says that, with `testFiles` set, test-affected passes only the files it matches.
- `docs/daily-use.md` (:91): the test-affected line says `testFiles` keeps non-test files out.
- No command or flag changes.
- `orca-lc evidence` stays as it is: it lists codegraph's affected files and runs none of them.

**Follow-up outside the diff, for the orchestrator:** set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`. That file is untracked: `.orca` is a link to the shared dir. Until the key is set, test-affected on Orca also passes the harness files, and run.sh FAILs them as `not a test file`. That is expected, and the per-file lines show the real results.

## Regression tests (`tests/temp-safety.test.sh`)

### Containment

These rules keep a regression from ever reaching the real `rm` or a path outside the test's own TMPDIR:

- Every fixture and stub lives under the test's own `$TMPDIR`. Each fixture runs through a nested `"$ORCA_SRC/tests/run.sh"`, so a `stop_file` kill ends only that fixture's group.
- Every nested run.sh starts with `$k/rmonly` first on PATH. It holds a recording `rm` that appends its arguments to the log and deletes nothing. Even run.sh's own cleanup of its root never reaches the real `rm`; the outer runner removes the leftovers with the test's TMPDIR.
- After sourcing `lib.sh` and `install-lib.sh`, each fixture body sets `PATH` to `$k/stubs` alone, unless its case says otherwise. That directory holds:
  - recording `rm`, `mkdir`, `git`, `cp`, `ln`, `chmod` and `mv`;
  - the case's own stubs, such as its `mktemp`, or a `sleep` that runs the real one.

  The stubs are `/bin/sh` scripts that use only builtins and have the log path baked in. A body that needs a real tool puts the real PATH back behind `$k/rmonly`, so the recording `rm` stays first.
- The fixture redefines `wrap` and `stub` so they only record. The real ones write `> "$d/bin/$1"`, a shell redirect that no PATH stub can intercept; with an empty `$d` that is `/bin/<tool>`.
- The sandbox cases run in link mode. Copy mode writes `$d/bin/ln` through the same kind of redirect. The fixture sets `links_ok=1` so link mode also runs where symlinks are missing.
- There is no root skip. Under these rules a regression running as root still reaches only stubs.
- A nested run.sh that might leave a process behind writes its output to a file, not a `$(...)`, so a stray fixture cannot hold the test open. Such a case waits for it with a bound, and on overrun KILLs run.sh's group. After run.sh has exited, a recorded pid gets a signal only as "Recorded pids" allows.
- **Recorded pids.** Cases 6 and 13 record the fixture's shell pid, P, which is also its group id, and its background child's pid. A recorded pid still alive once run.sh has exited fails the case. Then:
  - **The shell's pid P gets no signal.** A live P is either the fixture's shell or a process that took the number after the shell was reaped. A group check cannot tell them apart, since any group leader with pid P has group P. The shell needs no signal anyway: it ends once its child is gone. Case 6's shell waits only on its child, and case 13's waits on nothing.
  - **The child is KILLed only while it is still in the fixture's group.** The test reads the child's group with `ps -o pgid= -p <pid>`, spaces stripped, and KILLs it only when that is P. A pid whose group cannot be read gets no signal, and neither does one in another group. Git Bash has no `ps -o`, as `nested_agent` in `bin/orca-lc` already notes, so there the child is never KILLed. In that case the test still fails, and a real leftover `sleep 47` ends on its own.

  A reused child pid passes the check only if P has also been reused, as the group id of the process that took the child's pid.
- Case 13's nested run.sh inherits an exported `kill` function. It fakes only `kill -0`; every other call goes to `builtin kill` with the same arguments. run.sh's real signals are a TERM and then a KILL, both to `-P`. Both reach the fixture's own group while it is alive. Its child ignores TERM, so the group still has a member when the KILL goes out, and a live group's id cannot be handed out again. After that KILL, run.sh sends no real signal.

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
5. It waits for run.sh, up to 20s.

It asserts:

- run.sh exits 128+signal;
- both recorded pids are already gone when run.sh has exited, with no grace period;
- the fixture's marker is absent;
- the stub log is clean.

On failure the test KILLs the recorded child only as "Recorded pids" allows, and never signals the shell's pid. The pattern came from `signal_gate` in gate.test.sh, which has no such check (see Risks).

**Case 7: tree check.** It reads `tests/*.sh`, skipping its own file, which names the patterns. Comments count.

`where` prints each line as `file:line:function:text`. The function is the one whose body holds the line: a `name() {` line opens a body, and a `}` at column 0, or a body closed on its own line, ends it. `safe_rm` is written in that shape, so the allow-list below can name it.

The case makes three checks:

1. **`$(mktemp` only in its helpers.** `hits` gives `where`'s lines that hold `$(mktemp`. Each must be in lib.sh's `temp_dir`, or be run.sh's `root=$(mktemp -d)` line. The failure message names `temp_dir`.
2. **No `rm` of a whole HOME, anywhere in `tests/*.sh`.** A line is flagged when an `rm` command has an argument that is a whole HOME:
   - The `rm` command: the word `rm` after the line start, whitespace, or one of ``; & | ( { ` / \ ' "``, then whitespace.
   - The argument, in any position and after any flags, is one of:
     - `$HOME` or `${HOME}`;
     - a `${HOME…}` expansion with an operator: `${HOME:-…}`, `${HOME:?…}`, `${HOME:=…}`, `${HOME:+…}`, and each form without the colon;
     - the same for `SANDBOX_HOME`;
     - `~`.
   - The argument may be quoted or not. It may stand alone or be followed by any run of `/`, `.`, `*` and quotes, as in `"$HOME"/.*` or `"${HOME:?}"/`. After it comes whitespace, one of ``; & | ) ' ` ``, or the line end.
   - A path below the home passes, such as init.test.sh's `rm "$HOME/.claude.json"`, or `rm -rf ~/.claude`.
   - There is no allow-list. The failure message points at `reset_home`.
3. **No harness `rm` of a variable path outside `safe_rm`.** In `run.sh`, `lib.sh`, `install-lib.sh` and `safe-rm.sh`, an `rm` command with a `$` in its arguments stands only in `safe_rm`. The allow-list is `^safe-rm\.sh:[0-9]+:safe_rm:`.

Checks 2 and 3 each use a matcher. A matcher reads lines on stdin and prints the ones it flags, judging each line alone. `samples` first feeds it sample lines and checks it prints exactly the flag lines. A matcher that flags nothing, or flags everything, fails there, before the tree check it would make vacuous. `flagged` then runs it over the text of `where`'s lines and gives back each flagged line with its `file:line:function`.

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
rm -rf "${HOME:?}"/
rm -rf ~
```

It must pass:

```
rm "$HOME/.claude.json"
rm -rf "$HOME/.claude/skills"
rm -rf "$HOMEDIR"
confirm "$HOME"
mkdir -p "$HOME"
rm -rf ~/.claude
```

The harness matcher must flag `rm -rf "$root"`, `trap 'rm -rf "$d"' EXIT`, `rm -f "$x/y"` and `rm "$_p"`. It must pass `safe_rm "$d"` and `# rm -rf the dir`.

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

It then sets `ORCA_TEST_ROOT`, `ORCA_TEST_TOKEN` and `ORCA_TEST_REAL_HOME` to these values and calls `safe_rm` once per case, recording each status and message to a file. Each of these must be refused with status 1, `safe_rm: refused` and the reason shown, and no `rm` logged for it:

| Call | Reason |
|---|---|
| an empty argument | `no path given` |
| the token unset | `ORCA_TEST_TOKEN is empty` |
| the root unset | `no base: ORCA_TEST_ROOT is empty` |
| `/` | `is /` |
| the fake real HOME | `is the real HOME` |
| its parent, marked | `holds the real HOME` |
| a marked dir outside the root | `is not strictly under` |
| the root itself | `is not strictly under` |
| an unmarked dir inside the root | `has no .orca-test-dir marker` |
| a dir whose marker holds another token | `its .orca-test-dir holds another token` |
| a dir whose marker is a symlink to a good marker | `its .orca-test-dir is a symlink` |
| a symlink inside the root to a marked dir inside the root | `is a symlink` |

Where symlinks are missing, the two symlink calls are skipped. Two calls must succeed:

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

**Case 11: `guard` refuses a HOME outside the sandbox.** The fixture builds `d`, `$d/home` and a fake real HOME at `$d/up/home` in its setup. Putting the fake real HOME and the dir above it inside `$d` makes each refusal the HOME check's own. `SRC` holds a fake `install.sh` that only records its HOME, with builtins. The fixture runs `inst` once for each of these HOMEs:

- the fake real HOME;
- the dir above it;
- a dir outside `$d`;
- a symlink inside `$d` to a dir outside it, when symlinks work.

Each must FAIL with guard's reason. The fake install.sh must have recorded only one HOME: `$d/home/`, which passes.

**Case 12: markers, and run.sh's refusal.** The fixture first checks that `$ORCA_TEST_ROOT/.orca-test-dir` and `$ORCA_TEST_TMP/.orca-test-dir` hold `ORCA_TEST_TOKEN`. It then writes another token into its own `$ORCA_TEST_TMP/.orca-test-dir`. The nested run.sh must:

- print `safe_rm: refused` and `run.sh: kept <root>`;
- exit 1;
- log no `rm` for its root or for any path in it.

The sandbox's marker needs no case of its own: install.test.sh proves it. Without the marker, every case's cleanup is refused and stops the file.

**Case 13: run.sh gives up on a group that outlives its KILL.** No unprivileged process can be made to survive a KILL portably, so the case fakes only what run.sh sees:

- The nested run.sh inherits an exported `kill` function.
  - `kill -0 …` always succeeds, so the group never looks gone.
  - Every other call appends three things to the log, with the log path baked in and builtins only:
    - a `kill` line;
    - one `kill<TAB><arg>` line per argument;
    - `kill<TAB>live` or `kill<TAB>gone`: whether `builtin kill -0` on its last argument succeeded just before.

    It then runs `builtin kill` with the same arguments.
  - The function is defined and exported only in the subshell that execs the nested run.sh, so the test's own `kill` stays the builtin. The fixture inherits it too, and calls no `kill`.
- The fixture body runs with `$k/stubs` and a `sleep` stub that runs the real one, as in case 6. It does these, then ends normally:
  - records `$$` and `$ORCA_TEST_ROOT`;
  - runs `trap '' TERM`, starts a background `sleep 47` and records its pid;
  - runs `trap - TERM`.
- The child starts with TERM already ignored, and an ignored signal stays ignored across `fork` and `exec`. So run.sh's TERM leaves it running, and the group stays alive until run.sh's KILL. `( trap '' TERM; exec sleep 47 ) &` would not do: before its trap ran, there would be a moment in which run.sh's TERM could still end it.
- The fake `kill -0` alone makes run.sh's leftover check see the group and run `stop_running`. The child has two jobs: it keeps the group alive for the KILL, and its pid serves the check that nothing is left.
- A second `sleep` stub goes on run.sh's own PATH, after `$k/rmonly` so the recording `rm` stays first. It sleeps 0.01s whatever it is asked, so run.sh's 200 polls take about two seconds instead of twenty. The test's bound does not rely on it.
- The test starts run.sh as case 6 does: under `set -m`, in the background, with its output to `$k/out`. It waits for run.sh for up to 60s. On overrun it fails with "run.sh still running" and KILLs run.sh's group.

It asserts:

- run.sh exits 1;
- the output holds `run.sh: gave up on process group <shell pid>` and `run.sh: kept <root>`;
- the log shows a TERM, then a KILL, each sent to `-<shell pid>` while that group was alive (`live`);
- no `rm` names the root or a path in it, checked as in case 12;
- the stub log is clean;
- the recorded shell and child pids are gone. Nothing in run.sh checked that, so the test waits up to 5s for each. A pid still alive after that fails the case. The child is KILLed only as "Recorded pids" allows; the shell never is.

Before the fix, run.sh polls forever. The case then fails at its own 60s bound and KILLs run.sh's group. Nothing is left running: run.sh's real KILL already ended the fixture's child. Both callers run the same routine, so this one case covers the signal path too, and case 6 still covers a normal stop.

### `testFiles` cases (`tests/base.test.sh`)

They use the existing codegraph stub, which echoes the diff, and a `testCommand` that is a recording stub. That stub only logs its arguments and is never `tests/run.sh`, so a regression cannot fork-bomb.

- (a) `tests/run.sh`, `tests/lib.sh` and `tests/a.test.sh` changed, with `testFiles` `\.test\.sh$`: the stub got `tests/a.test.sh` alone, and the output names the other two as left out.
- (b) only `tests/lib.sh` changed: the stub was never called, the "no affected test files" message is printed, and the exit status is 0.
- (c) `testFiles` `(`: a non-zero exit, and the stub was never called.

Cases 4 and 14 stay as they are and prove the absent key.

### Running the cases before their fixes

Each case is written before its fix and seen failing, then passing after it:

- Cases 1–7 came right after the move and before any fix, run through `orca-lc test-affected`. That run reproduced the empty-`$d` path, which is safe only because of the containment rules above.
- Case 8 came before run.sh's refusal. Until that refusal landed, test-affected fork-bombed this branch, so the gate (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`) ran it.
- Case 7's widening and cases 9–12 came before their fixes, run through test-affected.
- Case 13 comes before the bounded wait. Against the unbounded wait it must fail at its own bound and leave no process.
- Case 13's `live` check comes before its child ignores TERM. With a child that does not ignore TERM, it must fail on the KILL's line: run.sh's TERM has already ended the child, so the KILL finds the group gone. The group checks in "Recorded pids" have no such step. They guard a KILL that only a regression reaches, and pid reuse cannot be forced.

## README

The paragraph in Contributing, right after "Run the tests with `bash tests/run.sh`…", says:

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

The bounded stop leaves the paragraph as it is. A group run.sh cannot stop keeps the temp root, so the root is still never removed before the group is stopped.

## Overlaps

- **PR #342 (ORCA-340):**
  - adds a parallel runner to `tests/run.sh` (`ORCA_TEST_JOBS`) and `run_case` to `lib.sh`;
  - rewrites `one()` into `one_body` plus `run_case`;
  - adds `tests/run.test.sh`.

  It rebases onto the move to `install-lib.sh`, onto run.sh's `safe_rm`, marker and token, and onto the bounded `stop_running`. It must keep one process group per file and the stop before cleanup. `run_case`, and any per-job dir it makes, deletes only through `safe_rm`, with the job dir marked.
- **PR #296:**
  - adds a per-file timeout to `tests/run.sh`, using `set -m` and `</dev/null`;
  - traps INT and TERM but not HUP;
  - adds `tests/run.test.sh`.

  A timeout kill is exactly what triggers this bug. Its rebase keeps the per-file group, the stop before cleanup, HUP, and the bound after the KILL; its timeout stops a file through `stop_running`.
- **Both #342 and #296** name every fixture file their `tests/run.test.sh` passes to run.sh with a `.test.sh` ending. run.sh FAILs any other name.
- **PR #325 (ORCA-302):** `lib.sh` env clearing, which keeps `ORCA_TEST_*`. It touches the lines next to the start checks.
- **README line 173:** all three PRs edit it. The new paragraph goes after it, so the conflict is only one of adjacent lines.
- **Shared test file:** neither PR's `tests/run.test.sh` is touched; the regression tests live in `temp-safety.test.sh` (Q4).
- **`bin/orca-lc`:** `cmd_test_affected`, `init_defaults` and the help text join the diff (`testFiles`). Open PRs that touch `init_defaults` or orca.example.json rebase onto the new key.

## Decisions

- When a temp step fails, the whole test file stops. This covers `mktemp` failing or giving an empty or non-directory result, a sandbox that cannot be built, and a failed HOME check. run.sh runs each file as its own process group, and the helper TERMs that group, which works inside `$(new_repo)` and `$(stale_repo)` too — user (Q1, recommended, accepted).
- `sandbox`, `one`, `both`, `wrap`, `stub`, `guard`, `inst` and the HOME helper move, with what they need, to a sourced `tests/install-lib.sh`, which `install.test.sh` and the regression fixture both source. #342 rebases onto the move — user (Q2, recommended, accepted).
- Regression fixtures are contained. They run through a nested `tests/run.sh` under the test's own TMPDIR. PATH holds only recording stubs, `rm` first, plus `mkdir`, `git`, `cp`, `ln` and `chmod`. `wrap` and `stub` are redefined to record. The sandbox cases use link mode. The tests also run as root — user (Q3, recommended, accepted).
- One new `tests/temp-safety.test.sh` holds both regression tests: the runner test loops over TERM, HUP and INT, and one case covers a temp failure inside `$(new_repo)`. This avoids the add/add conflict on `tests/run.test.sh` with #296 and #342 — user (Q4, recommended, accepted).
- `reset_home` replaces the 15 `rm -rf "$HOME"` sites only. It refuses and stops the file unless `HOME` is non-empty and under `$d`, and `$d` is under `$ORCA_TEST_TMP` and still a directory. Lines :210 (`$d/cfg`), :653, :655 and :845 keep their own removals — user (Q5, recommended, accepted). (Superseded 2026-12-14 in part: the checks stay, but `reset_home` makes a new home instead of `rm -rf`; see handoff decision 1 below.)
- A short new paragraph in README Contributing, after line 173, says the suite deletes and recreates its sandbox HOME and what guards the real one — user (Q6, recommended, accepted). (Superseded 2026-12-14: the paragraph says the suite never deletes a HOME; see "README".)
- `skip_specs: true`: no spec delta — user (Q7, recommended, accepted).
- run.sh checks its own `mktemp -d`. On failure it prints `run.sh: mktemp -d failed` on stderr and exits 1 before any file runs — user (readback 1, confirmed via the orchestrator).
- run.sh runs each file in its own process group with stdin from `/dev/null`. On TERM, HUP or INT it TERMs the file's group, KILLs it after 10s if anything is left, waits until it is gone, then removes `$root` and exits 128+signal — user (readback 2, confirmed via the orchestrator). (Superseded in part by the PR #350 local review, 2026-12-14: the wait after the KILL stops 10s later, and a group still there keeps the root and exits 1; see "2026-12-14: PR #350 local review" below.)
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
- The tree check flags an `rm` (any flags) whose argument is the home itself or everything in it: `$HOME` or `${HOME}`, quoted or not, optionally followed by `/`, `/.` or `/*`, and the same for `SANDBOX_HOME`. A path below the home passes; init.test.sh's `rm "$HOME/.claude.json"` removes a fixture file. The pattern gets its own sample-line test — user (2026-12-14 grilling Q5, recommended, accepted). (Widened by apply in task 9.4 and accepted by the user in the PR #350 local review; see below.)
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

### 2026-12-14: PR #350 local review

Two user decisions, taken after PR #350's local review, and what propose settled to carry them out.

- run.sh's stop stops waiting a set time after the KILL. If the group is still there, run.sh prints which group it gave up on, keeps its root through `keep_root`, and exits non-zero. This supersedes readback 2's "waits until it is gone" — user (PR #350 local review, 2026-12-14).
- proposal.md and design.md match what was built, and every superseded passage leaves their body. The design reads as one current text; this Decisions list keeps the history — user (PR #350 local review, 2026-12-14).
- Left out this time: rm-failure handling, the signal gap at `pid=$!`, guard's `$d` check, and the suggested simplifications — user (PR #350 local review, 2026-12-14).
- The gap between `safe_rm`'s checks and its `rm` is recorded as a risk. It is accepted and not fixed in this change; see "The gap between `safe_rm`'s checks and its `rm`" under Risks — user (PR #350 local review, 2026-12-14).
- `safe_rm` checks "strictly under the base" before "is or holds the real HOME". Both refuse and every check runs before any `rm`; the order only picks the reason, and it lets case 9 pin the root-equals-base edge — apply (task 9.6), accepted by the user (PR #350 local review, 2026-12-14).
- Case 7's HOME matcher also flags `~` and the `${HOME…}` operator forms (`${HOME:-…}`, `${HOME:?…}` and the rest), followed by any run of `/`, `.`, `*` and quotes. Its samples gain `rm -rf "${HOME:?}"/` and `rm -rf ~` to flag, and `rm -rf ~/.claude` to pass — apply (task 9.4), accepted by the user (PR #350 local review, 2026-12-14).
- run.sh refuses to start when `${TMPDIR:-/tmp}` does not resolve: `run.sh: TMPDIR is not an existing directory: <dir>`, exit 1 — apply (task 9.7), accepted by the user (PR #350 local review, 2026-12-14).
- The limit is 10s after the KILL, counted as 100 more polls of 0.1s, like the TERM grace. A KILL cannot be caught, so what is left 10s later is stuck and more waiting will not end it. 10s leaves a margin for slow teardown. The TERM grace and the limit together, 20s, stay inside the 30s `orca-lc gate`'s timeout gives between its TERM and its KILL, so run.sh still names the group and keeps its root before that KILL — propose, following the bounded-wait decision.
- A stop that gives up exits 1 through `keep_root` in the signal path too, not 128+signal, as every refusal in run.sh does — propose, following the bounded-wait decision.
- Case 13 fakes only what run.sh sees, because no unprivileged process can be made to survive a KILL portably. The nested run.sh inherits an exported `kill` whose `kill -0` always succeeds, while every other call reaches `builtin kill`. A 0.01s `sleep` stub on run.sh's PATH keeps the case short, and the test's own 60s bound does not rely on it — propose, following the bounded-wait decision.
- Case 13 is written and seen failing before the fix: against the unbounded wait it fails at its own bound and leaves no process — propose, following the first round's order.
- README stays as it is. Its sentence, that a signal stops the file's group before the temp root is removed, still holds: a group that is not stopped keeps the root — propose.

### 2026-12-14: PR #350 local review round 2

The user picked the recommended fix for each finding below. Propose settled how to carry them out.

- Case 13 must never signal a process outside its fixture. The fixture's leftover child ignores TERM, so the fixture's group is still alive when run.sh's real KILL lands, and a live group's id cannot be handed out again. Before any KILL of a recorded pid, the test checks that the pid is still in the fixture's group (pgid = P). The test comment and design.md stop claiming that the only real signals are run.sh's own, to the fixture's group. This fixes the review's Blocker — user (PR #350 local review round 2, 2026-12-14).
- Case 6 gets the same check before it KILLs a recorded pid. Risks records that gate.test.sh's `signal_gate` on main keeps the old pattern, and #351 follows it up; #347 does not touch that file — user (PR #350 local review round 2, 2026-12-14).
- design.md states what a stop leaves, with no code change. A leftover stop keeps the file's pass or fail result. A run a signal interrupts exits 128+signal. A stop that gives up exits 1 through `keep_root` — user (PR #350 local review round 2, 2026-12-14).
- Four text fixes ride along:
  - design.md no longer says `temp_dir`'s dirs are never deleted one by one;
  - the `$(new_repo)` count is now 43 calls in 23 files;
  - case 13's comment gives the right reason the leftover check runs;
  - temp-safety.test.sh's long header line is rewrapped.

  — user (PR #350 local review round 2, 2026-12-14).
- The round's other suggestions stay as they are, as the user chose in round 1 — user (PR #350 local review round 2, 2026-12-14).
- The fixture runs `trap '' TERM` before it starts `sleep 47 &`, then `trap - TERM`, so the child starts with TERM ignored. The form `( trap '' TERM; exec sleep 47 ) &` leaves a moment, before the subshell's trap runs, in which run.sh's TERM could still end the child and free the group — propose, following the round's first decision.
- The shell's recorded pid P gets no signal; only the child is KILLed, after the group check. A group check cannot tell the fixture's shell from any later group leader that takes the pid P. The shell needs no signal, since it ends once its child is gone — propose, following the round's first decision.
- The group check reads `ps -o pgid= -p <pid>`. A pid whose group cannot be read gets no signal. That covers Git Bash, which has no `ps -o`, as `nested_agent` in `bin/orca-lc` already does — propose, following the round's first decision.
- Case 13's red step is a `live` check. Before forwarding each signal, the fake `kill` logs whether its target group was alive, and the case expects `live` for both the TERM and the KILL. It is written and seen failing before the child ignores TERM. The group checks have no red step, since pid reuse cannot be forced — propose, following the handoff's request for a red step if a meaningful one exists.
- The overrun KILL of run.sh's own group in cases 6 and 13 stays as it is in #347, and Risks records its window. It is not narrowed here: it needs a better solution, which Urgent follow-up #352 owns — user (PR #350 local review round 2, 2026-12-14).

## Risks

- **`set -m` portability.** `run_gate` already relies on `set -m` and group kills on Linux, macOS bash 3.2 and Git Bash. bash ≥3.1 has `printf -v`.
- **stdin.** Test files now read stdin from `/dev/null`. Under `orca-lc gate` they already did; only a bare `tests/run.sh` at a terminal changes.
- **TERM ignored.** A test that ignores TERM delays a stop by up to 10s, then gets KILLed. No test file traps TERM, HUP or INT today. Case 13's nested fixture is the one exception: it starts a child with TERM ignored on purpose, and its nested run.sh KILLs it.
- **A group that outlives its KILL.** run.sh gives up 10s after the KILL, names the group, keeps its root and exits 1. The stuck process stays; ending it is the user's call, and a process in D state may need its I/O to finish or a reboot. Nothing is deleted.
- **A slow poll.** The limits count polls, so a slow fork stretches them: on Git Bash, 200 polls may outlast the 30s between the gate timeout's TERM and its KILL. That KILL then ends run.sh before its give-up line. The EXIT trap never runs, so the root is kept all the same.
- **Processes outside the group.** The group kill does not reach processes that left the group: a `setsid`, or `orca-lc gate`'s own `set -m` group inside gate tests. `run_gate`'s trap forwards to its group, and the `setsid` tests clean up after themselves.
- **Outside run.sh.** `stop_file` falls back to `exit` when the file is not its own group, so a stop inside `$(...)` would then end only the substitution. lib.sh already refuses to start without run.sh's `ORCA_TEST_TMP`.
- **Rebase cost.** #342 rebases onto the move and onto run.sh's process-group logic, and #296 onto the signal handling.
- **Not-a-test noise until the follow-up.** Until Orca's `.orca/config.json` sets `testFiles` and the installed `orca-lc` carries it, `test-affected` on Orca passes the harness files to run.sh. run.sh FAILs each as `not a test file`, and the run exits 1 even when every real test passes. Read the per-file lines. The gate is unaffected: it runs run.sh with no arguments.
- **Resolving TMPDIR.** On macOS `/tmp` and `$TMPDIR` are symlinks (`/private/...`), and Git Bash maps paths. Every comparison uses `pwd -P` results on both sides, so the resolved root still lies under the resolved base. A system where `pwd -P` and `mktemp -d` disagree after resolving makes run.sh refuse to start, which is safe.
- **The tree check is a pattern, not a proof.** `find -delete`, `xargs rm`, `eval` or an `rm` built in a variable escape it. `safe_rm`, the markers, `guard` and the containment are the real protection; the check only stops the plain regressions.
- **The gap between `safe_rm`'s checks and its `rm`.** `safe_rm` resolves the path, makes its checks, then runs `rm -rf -- <resolved>`. Between the checks and the `rm`, a folder in the middle of the resolved path could be swapped for a symlink, and the `rm` would follow it.
  - Using the gap takes a live process outside the stopped group that writes inside the run's temp root.
  - It cannot reach a HOME:
    - the resolved path ends in a `mktemp` name or a numbered one (`$root`, `$root/<n>`, a sandbox `$d`), and that name cannot name a real HOME;
    - the base is resolved again on every call, so a swap made before the call is caught by the checks;
    - the checks pass only for a dir whose marker holds the run's token.

  Accepted, not fixed in this change (PR #350 local review, 2026-12-14).
- **A missing marker stops a file.** A `sandbox` that fails to write its marker stops the file, and a marker lost mid-case makes `one()`'s cleanup refuse and stop it too. That is a loud failure that leaves a temp dir behind, never a delete.
- **#342's job dirs.** A parallel runner that deletes its job dirs with a bare `rm` would fail case 7. #342 must use `safe_rm` and mark each job dir.
- **`signal_gate` on main.** Case 6's pattern came from `signal_gate` in gate.test.sh. That function still sends a TERM to the recorded pid it finds alive 3s after its signal (`kill "$(cat "$pf")"`), with no check that the pid is still the fixture's. On a host that hands pids out again quickly, it could reach a process outside its fixture. #347 does not touch gate.test.sh; follow-up issue #351.
- **The overrun KILL.** On overrun, cases 6 and 13 KILL run.sh's group right after a `kill -0` found run.sh alive. Bash reaps a finished background job on its own, so the KILL could reach a stranger's group only if run.sh ended between those two builtins and its group id were handed out again at once. #347 leaves it as it is; it is open in follow-up #352, which owns a better solution.
