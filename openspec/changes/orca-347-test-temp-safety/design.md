This is the design as built, with the decisions from Excalimbito's PR #350 review (2026-12-15) carried in. It describes one current design: where a later decision replaced an earlier one, only the current form appears below. "Decisions" at the end lists the decisions in force, each with who made it. Line numbers marked "base" are this change's base branch, the lines issue #347 cites. The others are this branch's as of 2026-12-15; the guard line moves most test files' lines down by one or two.

## Goal and rules

Issue #347: `tests/install.test.sh` ran `rm -rf /home` when a test file outlived its temp root and `mktemp -d` came back empty. On 2026-12-14 the user set the goal: the suite never deletes a critical HOME, whatever else goes wrong. Four rules follow from it:

- No test code deletes a HOME. A HOME reset makes a new dir and points at it.
- Every harness delete goes through one guarded `safe_rm`.
- `safe_rm` deletes only a directory that carries this run's marker.
- `tests/run.sh` never runs a file that is not a test: it skips it. This ends the fork bomb.

Two walls, set by the user on 2026-12-15, hold for everything this change adds or keeps in `run.sh`, `lib.sh`, `install-lib.sh` and the cases it owns:

- Nothing waits on a timer or a timeout: no sleep loop, no poll, no time bound. An error is handled where it happens and signals back. Case 6's bounded waits belong to #352 and stay as they are here.
- A process group is signalled only while a process run.sh controls is alive in it (the anchor, below), never through a saved pid.

Under those rules sit the runner's fixes. A lost or bad temp dir stops the test file. A signal to the runner KILLs the running file's group before its temp root goes. A test file run any other way than through run.sh stops at its guard line.

"Harness" means the files under `tests/` whose names do not end in `.test.sh`: `run.sh`, `lib.sh`, `install-lib.sh` and `safe-rm.sh`. "Case code" means the `*.test.sh` files.

## Runner (`tests/run.sh`)

### Marker, token and the run's env

Before it makes its root, run.sh does these, in order. Each failure prints its line on stderr and exits 1.

1. It refuses to start when TERM is ignored on entry: `run.sh: TERM is ignored on entry; not started`. The check is a probe, `"$BASH" -c 'kill -TERM $$; echo ignored'` with its stderr dropped: the child inherits run.sh's dispositions, so it prints `ignored` only when TERM is ignored. `trap -p TERM` cannot tell, because bash 3.2 prints nothing for a signal ignored on entry. Only TERM is checked: INT is ignored for any background start without job control, and HUP under `nohup`, and both are legitimate.
2. It sources `safe-rm.sh`.
3. `ORCA_TEST_REAL_HOME` is run.sh's own `HOME`, resolved through `resolve_dir`.
   - It is always run.sh's own: an inherited value is overwritten, so a caller cannot point it elsewhere.
   - An empty `HOME`, or one that does not resolve, gives `run.sh: HOME is not an existing directory`.
   - A nested run.sh records the outer file's sandbox HOME. Containment keeps the real HOME safe there: the nested root sits inside the outer one.
4. `ORCA_TEST_TOKEN` is 16 bytes of `/dev/urandom` as 32 hex characters, from `od -An -N16 -tx1 /dev/urandom | tr -d ' \n'`. Anything else gives `run.sh: cannot make a run token`. A nested run.sh makes its own token.
5. `base` is `${TMPDIR:-/tmp}`, resolved. When it does not resolve, run.sh prints `run.sh: TMPDIR is not an existing directory: <dir>`.

`ORCA_TEST_ROOT`, the resolved root, follows once the root is made. All three names are exported to every test file next to `ORCA_TEST_TMP`. The `ORCA_TEST_` prefix keeps them through PR #325, which clears every other exported `ORCA_*` in lib.sh.

**Marker.** The marker is `.orca-test-dir`: the token and a newline, written with `printf >`. Who writes it, and what a failed write does:

| Written by | Into | When | A failed write |
|---|---|---|---|
| run.sh | `$root` | right after the root check, before any file runs | `run.sh: cannot mark <root>`, exit 1; the root is left |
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

  Each failure exits 1 before any file runs, and deletes nothing (case 14).
- From there on, `root` is the resolved path, exported as `ORCA_TEST_ROOT`.
- run.sh marks the root (table above).
- There is no EXIT trap. run.sh deletes the root, with `safe_rm "$root" "$base" || keep_root`, in exactly two places: at the normal end, and in the signal handler once the running file's group is gone (see "Stopping a file"). Any other end of run.sh keeps the root in TMPDIR, so nothing is ever deleted under a file that may still run.
- `keep_root` prints `run.sh: kept <root>` on stderr and exits 1. A refused delete in run.sh ends in it, and so does a failed mark of a file's dir. Nothing more runs, and nothing is deleted.

### Only test files

run.sh checks each named file before `bash -n`, and skips one that fails the check without ever sourcing it. See "The fork bomb".

### One process group per file: the anchor

For each file, run.sh makes `$root/<n>` and marks it. It then starts the file's anchor, a `bash -c` wrapper, the way `run_gate` in `bin/orca-lc` starts the gate:

- `set -m`
- `ORCA_TEST_TMP="$root/<n>" "$BASH" -c '<anchor>' _ "$here/lib.sh" "$f" "$root/<n>.ok" "<signal list>" </dev/null &`
- `set +m`
- `{ wait; } 2>/dev/null`

run.sh keeps no pid: `%%` names the anchor in the job table. `set -m` gives three things:

- The anchor leads its own process group, so the group id is its pid. `$$` in the test file is the anchor's pid too, since `$$` in a subshell is the parent shell's. Every case subshell, every `$(...)` and every child the file starts is in that group, unless it moves itself out (#354).
- The anchor starts with INT at its default. A job started without `set -m` ignores INT, and so do its children.
- stdin is `/dev/null`, so a file in a background group never stops on a terminal read. `run_gate` already gives `run.sh` `/dev/null`.

The anchor does, in order:

1. **It checks that it leads its group:** `kill -0 -- -$$`. A group with that id exists only if the anchor made it, since a process can join only a group that exists or one whose id is its own pid. Otherwise it prints `run.sh: <file> got no process group of its own; not run` and exits 1, so its `kill -KILL 0` can never reach run.sh's caller. The file then counts as a FAIL.
2. **It traps each listed signal with `kill -KILL 0`**: its own group, itself included. It catches the signals rather than ignoring them, so the test it starts gets the default dispositions back.
3. **It runs the test in the background and waits for it:** `( trap - INT QUIT; . lib.sh; cd "$TMPDIR" || exit 1; . "$f"; [ "$fails" = 0 ] && : > "$ok" ) &`, then `{ wait; } 2>/dev/null`. Bash runs a trap only after a foreground child returns, but `wait` returns as soon as a trapped signal arrives, so a signal to the group KILLs it at once. `trap - INT QUIT` undoes the ignore bash gives a background command without job control.
4. **Its last act is `kill -KILL 0`.** Whatever the file left behind in its group ends with the anchor. There is nothing to wait for and no grace to give: run.sh owns every temp dir, so a test has nothing of its own to clean up.

Both waits drop stderr, so no `Killed` or `Terminated` job-status line reaches the output.

After the anchor has gone:

1. `safe_rm "$root/<n>" || keep_root`.
2. Without `$root/<n>.ok`, run.sh prints `  FAIL: failed asserts, or exited before its end`.

### Stopping a file

run.sh signals a file only through the job table, `%%`, and only while the anchor is alive. `%%` names the anchor until run.sh has waited for it; after that bash answers `no such job`. A group's id cannot be handed out again while the group has a member, and the anchor is one until the KILL ends it. So run.sh's signal always reaches the file's own group.

The stop is `kill -KILL %% 2>/dev/null`, then `{ wait; } 2>/dev/null`. It is the same KILL the anchor would send itself: no TERM first, no poll and no bound. A KILL cannot be caught, blocked or ignored, so `wait` returns once the anchor is dead.

**Signals.** run.sh traps each of HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS, the catchable signals whose default ends a script. Each name is trapped on its own, as `on_signal <n>`, after `kill -l <name>` confirms the platform knows it, so a name one platform lacks sets no trap and prints nothing. The handler:

1. ignores all 19, so a repeat cannot run it twice;
2. stops the running file, as above;
3. runs `safe_rm "$root" "$base" || keep_root`;
4. exits 128+signal: HUP 129, INT 130, TERM 143, and so on.

The handler is needed because a signal reaches the file's group only when it is sent there:

- a tool killing the command sends TERM to run.sh's pid or group;
- a closing terminal's HUP and Ctrl-C's INT go to the foreground group.

What a stop leaves depends on how the file ended:

- **Its own end.** The file keeps its own result: it passed if it wrote `$root/<n>.ok`, and otherwise gets the FAIL line. A child left running is KILLed by the anchor and does not fail a file whose asserts passed.
- **`stop_file`.** The KILL ends the anchor too, so there is no `.ok` and the file gets the FAIL line.
- **A listed signal to run.sh.** run.sh exits 128+signal right after the stop and the root's delete. It prints no FAIL line and no `N/M test files passed` summary.
- **Any other end of run.sh** (an unlisted signal such as STKFLT, or KILL). The anchor runs on, still KILLs its group when the test ends, and the root stays in TMPDIR.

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
4. sets `SANDBOX_HOME=$TMPDIR/home`, exports `HOME=$SANDBOX_HOME` and makes it. `TMPDIR` is `$ORCA_TEST_TMP` as given, not resolved, so `"$HOME" = "$ORCA_TEST_TMP/home"` holds by construction on every platform: the guard line (below) compares text, never resolved paths.

### `stop_file <reason>`

`stop_file` ends the whole test file:

1. It prints `  FAIL: <reason>; stopping this test file` on stderr.
2. It runs `kill -KILL -- "-$$"`.
3. It runs `exit 1`.

Under run.sh, `$$` in the test file is the anchor's pid, which is the file's group id. The anchor is alive, waiting on the test, so that id cannot have been handed out again. The one KILL ends the test, its subshells, anything it left and the anchor, from inside a `$(new_repo)` or `$(stale_repo)` too. No `.ok` is written, so run.sh counts the file as a FAIL.

Outside run.sh, lib.sh and the guard line keep a file from getting this far. If something still calls `stop_file` there, a caller that leads its own group has that group KILLed; otherwise the KILL fails and `exit 1` ends the shell or subshell that called it.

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

## The guard line

Each of the 31 `tests/*.test.sh` files has this exact line as its first line that is neither blank nor a comment:

```
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; return 1 2>/dev/null || exit 1; }
```

- It stops the file unless lib.sh has sandboxed HOME. A stray `ORCA_TEST_TMP` export alone does not pass.
- `return 1` ends a sourced file, and `exit 1` a file run directly. Header comments stay above it.
- Under run.sh it always holds (see lib.sh step 4), so its `return 1`, which would let a sourced file end without a FAIL, cannot happen there.
- It replaces the two guards before it: install-keep.test.sh's (`:4-7`) and install-config-dir.test.sh's (`:1-2`).
- Case 7 fails any `*.test.sh` without it.
- The comparison is textual, so macOS's `/private/var` and Git Bash's path mapping do not reach it. Neither platform was run for this change.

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

- `$d` is non-empty and resolves through `resolve_dir`;
- `ORCA_TEST_REAL_HOME` resolves;
- `HOME` resolves;
- `CLAUDE_CONFIG_DIR`, when set, is absolute and resolves as below;
- each of HOME and `CLAUDE_CONFIG_DIR` passes one shared check.

**Resolving `CLAUDE_CONFIG_DIR`.** Several install.test.sh cases (:154, :163, :392, :474) set it to `$d/cfg` before that dir exists, and :154 asserts install.sh does not make it. So it may name a dir that does not exist yet:

- Trailing slashes are dropped. Then its last components are stripped until what is left is an existing dir; an empty remainder counts as `/`.
- A stripped component that is `.` or `..` gives `guard: CLAUDE_CONFIG_DIR has . or .. past its nearest existing dir: <value>`. `mkdir -p` would follow it.
- The remainder is resolved through `resolve_dir`, and the stripped tail put back.

An existing `$d/cfg/../cfg`, as install.test.sh :135 spells it, resolves whole and passes. A dangling symlink in the tail is judged by its own path, not its target; `mkdir -p` fails on it (`File exists`, GNU coreutils, scratch), so install.sh cannot make the config dir through it. HOME must exist, as before.

**The shared check.** For `<NAME>` HOME or `CLAUDE_CONFIG_DIR`, with the resolved value `v`:

- `v` is not the resolved real HOME: `guard: <NAME> is the real HOME: <value>`;
- `v` is not a dir above it: `guard: <NAME> is above the real HOME: <value>`;
- `v` lies strictly under the resolved `$d`: `guard: <NAME> is outside the sandbox: <value>`.

The HOME messages are those guard prints today; `CLAUDE_CONFIG_DIR outside the sandbox: …` goes. The check's function name is apply's choice; it lives in install-lib.sh.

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
| run.sh's root, at the normal end and in the signal handler | `safe_rm "$root" "$base" \|\| keep_root` |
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

Each deletes a fixture inside a dir the harness built and checked, and none names a HOME whole. Case 7's HOME rule, while it stays, keeps it that way; that deletes go through `safe_rm` is an authors' rule (see "README").

## The fork bomb

How it happened:

- `cmd_test_affected` in `bin/orca-lc` passed every path `codegraph affected` prints to `testCommand`.
- codegraph counts `tests/lib.sh` and `tests/run.sh` as affected test files.
- Orca's `testCommand` is `bash tests/run.sh`, which sources each file it is given.
- Given `run.sh` itself, run.sh recursed about 8,300 levels on this branch. A failed fork also left `$(mktemp -d)` empty.

The fix: **`tests/run.sh` skips a file that is not a test.** It checks every named file first, before `bash -n` and before sourcing, in this order:

1. A file that does not exist gets its `== <name>` line and a counted `  FAIL: no such file: <name>`, as on base.
2. A file whose name, or the name of its real path (`realpath`), does not end in `.test.sh` is skipped: `SKIP: <file> is not a test file` on stdout, at column 0, where `<file>` is the path as given. It gets no `==` line, is not counted, and is never sourced. The realpath check catches an `x.test.sh` link to `run.sh`.

The summary reads `N/M test files passed`, followed by `, K skipped` when K is above 0. run.sh exits 0 when no counted file failed and at least one file was given, counted or skipped. So a run whose every named file was skipped passes (`0/0 test files passed, 1 skipped`), and a bare `tests/run.sh` that finds no test file still fails: the default glob `"$here"/*.test.sh` stays literal, and the literal name gets `FAIL: no such file`. The default glob always meets the name check.

The `orca-lc` on PATH is the installed stable copy, not this branch's `bin/orca-lc`, so this skip is the fix that protects this branch. Filtering in `orca-lc test-affected` itself (`testFiles`) is #301's; `bin/orca-lc`, `orca.example.json`, `README.md`'s config table and `docs/daily-use.md` stay as on base.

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
- A nested run.sh that might leave a process behind writes its output to a file or a fifo, never a `$(...)`, so a stray fixture cannot hold the test open. Only case 6 waits with a bound and KILLs run.sh's group on overrun; those waits are #352's and stay as they are. Cases 14-17 wait on run.sh, on a fifo or on EOF, never on a bound.
- **Recorded pids.** Case 6 records the fixture's shell pid and its background child's pid. A recorded pid still alive once run.sh has exited fails the case. Nothing is signalled through a recorded pid: a leftover `sleep 47` ends on its own.
- The harness uses no fds 6-9, so the cases may use them for their fifos. A nested run.sh and its files inherit them.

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

Its polls, its signal to run.sh's pid and its overrun KILL stay as they are; #352 owns them. A recorded pid alive after run.sh has exited fails the case, and nothing is signalled through it.

**Case 7: tree check.** It reads `tests/*.sh`. Comments count. It makes two checks:

1. **`mktemp` only in its helpers.** It skips its own file, which names the patterns. A line holding `$(mktemp` or `` `mktemp `` stands only at two exact lines: lib.sh's `_temp_dir_v=$(mktemp -d); _temp_dir_s=$?` in `temp_dir`, and run.sh's `root=$(mktemp -d)`. The failure message names `temp_dir`.
2. **The guard line.** Each `tests/*.test.sh`, its own file included, has the exact guard line (see "The guard line") as its first line that is neither blank nor a comment. The failure names the file.

The home-rm rule (no `rm` of a whole HOME) and the harness-rm rule (no harness `rm` of a variable path outside `safe_rm`) go, with the samples self-test and the function tracker, only if apply's mutation runs (tasks 12.10) show that a behaviour test catches every mutation listed for that rule. A rule with an uncaught mutation stays as it is, with its samples and, for the harness rule, the tracker its `safe_rm` allow-list needs. Case 7 is a lint, not proof (see Risks).

**Case 8: run.sh skips a non-test file.** A nested run.sh gets three files:

- `$k/plain.sh`, which writes a marker if it is ever sourced;
- `$k/link.test.sh`, a symlink to `plain.sh`, when symlinks work;
- a passing `$k/f.test.sh`.

The test asserts:

- a `SKIP: <path> is not a test file` line for each of the first two, and no `==` line for them;
- exit 0, and `1/1 test files passed, 2 skipped` (`1 skipped` without symlinks);
- the marker is absent.

Then `plain.sh` alone: exit 0 and `0/0 test files passed, 1 skipped`. Then a bare run: `run.sh` and `safe-rm.sh` copied into an empty `$k/bare`, run with no argument, exit 1 with `FAIL: no such file` and `0/1 test files passed`.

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

**Case 11: `guard` refuses a HOME or a config dir outside the sandbox.** The fixture builds `d`, `$d/home` and a fake real HOME at `$d/up/home` in its setup. Putting the fake real HOME and the dir above it inside `$d` makes each refusal the check's own. `SRC` holds a fake `install.sh` that only records its HOME and `CLAUDE_CONFIG_DIR`, with builtins. The fixture runs `inst` once for each of these HOMEs:

- the fake real HOME;
- the dir above it;
- a dir outside `$d`;
- a symlink inside `$d` to a dir outside it, when symlinks work;
- `$d/home/`, which passes.

Then, with `HOME=$d/home/`, once for each of these `CLAUDE_CONFIG_DIR`s:

- `$d/x/../..`, with `$d/x` made: it resolves to `$d`'s parent, which is above the fake real HOME;
- `$d/y/../..`, with no `$d/y`: the `.` or `..` refusal;
- the symlink `$d/out` to a dir outside, when symlinks work;
- `$d/up/home`, the fake real HOME;
- `$d/cfg`, which does not exist yet and passes.

Each refusal must FAIL with guard's reason. The fake install.sh must have recorded exactly two runs: `$d/home/` with no config dir, and `$d/home/` with `$d/cfg`.

**Case 12: markers, and run.sh's refusal.** The fixture first checks that `$ORCA_TEST_ROOT/.orca-test-dir` and `$ORCA_TEST_TMP/.orca-test-dir` hold `ORCA_TEST_TOKEN`. It then writes another token into its own `$ORCA_TEST_TMP/.orca-test-dir`. The nested run.sh must:

- print `safe_rm: refused` and `run.sh: kept <root>`;
- exit 1;
- log no `rm` for its root or for any path in it.

The sandbox's marker needs no case of its own: install.test.sh proves it. Without the marker, every case's cleanup is refused and stops the file.

Case number 13 is not reused.

**Case 14: run.sh's own `mktemp -d` checks.** A stub `mktemp` stands on the nested run.sh's own PATH, after `$k/rmonly`, with `TMPDIR=$k/tmp`. It runs in three shapes:

1. it exits 1 and prints `$k/gone`, which does not exist;
2. it prints `$k/tmp/afile`, a regular file;
3. it prints `$k/outside`, a dir outside TMPDIR.

For each, the test asserts run.sh's message (`mktemp -d failed`, then `mktemp -d failed`, then `gave a dir outside`), exit 1, no `==` line, no `rm` in the log, and no marker in `$k/outside`. There is no empty-output shape: under the mutation it would mark `/` as `/.orca-test-dir`, and a test run as root would write it.

**Case 15: the stop comes before the delete.** A probe `rm` first on the nested run.sh's PATH records its arguments, deletes nothing, and asks whether a fixture process is still alive:

- The test holds a fifo pair: fd 9 read-write on `p1`, and fd 8 the read end of `P2` with no writer of its own.
- The fixture's child opens `P2` for writing, prints `ready`, sends its output to `/dev/null`, then reads a line from fd 9, answers `alive` on `P2`, and reads again.
- The probe `rm` checks it holds fds 8 and 9, sends `ping` on fd 9, and reads fd 8. A live child answers `alive`. A dead one has closed `P2`'s only writer, so the read ends at once on EOF: `none`.
- run.sh's stdout and stderr go to a fifo `$k/out` that the test reads until `ready` or EOF. EOF means everything died before the fixture was ready: the case fails with `fixture never ready` and sends nothing. So nothing waits on a timer and nothing can hang.
- Once `ready` is read, the test sends TERM to run.sh's pid alone (`kill -TERM %%` on a job started without `set -m`), waits for it, and reads the rest of `$k/out`. It holds `$k/out` open until run.sh has exited, so run.sh never gets a PIPE.

It asserts exit 143, the probe's `none` for the root's `rm`, and no `LIVE` line.

**Case 16: the anchor KILLs what the file left.** The fixture leaves the same kind of child, started through `read -r _ < <(…)` so the file waits for `ready` before it ends and passes. The nested run.sh runs in the foreground with its output in a file; the probe `rm` runs at the file's own `safe_rm`. It asserts exit 0, `1/1 test files passed`, no `LIVE` line and no `Killed` or `Terminated` line. Without the anchor's final KILL the child is still there and answers `LIVE`, then ends after the next ping, so the mutation cannot hang the test. The test closes fds 8 and 9 after the case.

**Case 17: TERM ignored on entry.** `( trap '' TERM; exec run.sh f.test.sh )`. It asserts exit 1, `TERM is ignored on entry`, no `==` line, no `rm` in the log, and no marker.

### Running the cases before their fixes

Each case is written before its fix and seen failing, then passing after it:

- Cases 1–7 came right after the move and before any fix, run through `orca-lc test-affected`. That run reproduced the empty-`$d` path, which is safe only because of the containment rules above.
- Case 8 came before run.sh's refusal. Until that refusal landed, test-affected fork-bombed this branch, so the gate (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`) ran it.
- Case 7's widening and cases 9–12 came before their fixes, run through test-affected.

The cases Excalimbito's review changes or adds (tasks 12.2) fail first like this:

- case 8 on the counted `FAIL: not a test file`;
- case 11 on the old `CLAUDE_CONFIG_DIR` check;
- case 14 on Excalimbito's mutation, the mktemp checks replaced by `rr=$root`: shapes 1 and 2 fail on the message (`cannot mark`), shape 3 runs the file;
- case 15 on the other mutation, `safe_rm` moved before the stop in the handler: the probe answers `LIVE`;
- case 16 against the anchor without its last `kill -KILL 0`;
- case 17 before the refusal.

Cases 15 and 16 were run in scratch, on bash 5.3 and 3.2, against a toy runner of this shape: 30 to 60 runs each, all `none` with the fix and all `LIVE` with the mutation.

## README

The paragraph in Contributing, right after "Run the tests with `bash tests/run.sh`…", says:

- the suite never deletes a `HOME`: a case that needs a fresh one gets a new empty dir in its sandbox, and the old one goes when the sandbox does;
- every directory the harness deletes goes through `safe_rm` (`tests/safe-rm.sh`), an authors' rule. It resolves symlinks and refuses:
  - `/`;
  - the real `HOME` and every directory above it;
  - anything outside the run's temp root;
  - any directory without the run's `.orca-test-dir` marker;
- each test file gets its own temp root with `HOME` inside it, and `temp_dir` stops the file unless `mktemp -d` gave a directory under that root;
- any of HUP, INT, QUIT, ILL, TRAP, ABRT, BUS, FPE, USR1, SEGV, USR2, PIPE, ALRM, TERM, XCPU, XFSZ, VTALRM, PROF or SYS to `tests/run.sh`, and the end of each file, leaves no process in the file's own process group; a process that starts its own group or session is not covered (#354);
- `tests/run.sh` skips a file that is not a `*.test.sh`;
- what the tree check (temp-safety case 7) checks: temp dirs come only from `temp_dir`, and every test file starts with the guard line;
- run the suite only through `tests/run.sh`, `orca-lc test-affected` or `orca-lc gate`, and never set `TMPDIR`, `ORCA_TEST_TMP` or any other `ORCA_TEST_*` by hand.

## Overlaps

- **PR #342 (ORCA-340):**
  - adds a parallel runner to `tests/run.sh` (`ORCA_TEST_JOBS`) and `run_case` to `lib.sh`;
  - rewrites `one()` into `one_body` plus `run_case`;
  - adds `tests/run.test.sh`.

  It rebases onto the move to `install-lib.sh`, onto run.sh's `safe_rm`, marker and token, and onto the anchor. It must keep one anchored process group per file and the KILL before cleanup. `run_case`, and any per-job dir it makes, deletes only through `safe_rm`, with the job dir marked.
- **PR #296:**
  - adds a per-file timeout to `tests/run.sh`, using `set -m` and `</dev/null`;
  - traps INT and TERM but not HUP;
  - adds `tests/run.test.sh`.

  A timeout kill is exactly what triggers this bug. Its rebase keeps the anchor, the signal list and the KILL before cleanup; its timeout, if the user's timer rule leaves it one, stops a file with `kill -KILL %%` and `wait`.
- **Both #342 and #296** name every fixture file their `tests/run.test.sh` passes to run.sh with a `.test.sh` ending. run.sh skips any other name.
- **PR #325 (ORCA-302):** `lib.sh` env clearing, which keeps `ORCA_TEST_*`. It touches the lines next to the start checks.
- **README line 173:** all three PRs edit it. The new paragraph goes after it, so the conflict is only one of adjacent lines.
- **Shared test file:** neither PR's `tests/run.test.sh` is touched; the regression tests live in `temp-safety.test.sh` (Q4).
- **#301** owns `testFiles`, **#351** gate.test.sh's `signal_gate`, **#352** case 6's waits and overrun KILL, and **#354** processes that leave the file's group.

## Decisions

- When a temp step fails, the whole test file stops. This covers `mktemp` failing or giving an empty or non-directory result, a sandbox that cannot be built, and a failed HOME check. run.sh runs each file as its own process group, and the helper stops that group, which works inside `$(new_repo)` and `$(stale_repo)` too — user (Q1, recommended, accepted).
- `sandbox`, `one`, `both`, `wrap`, `stub`, `guard`, `inst` and the HOME helper move, with what they need, to a sourced `tests/install-lib.sh`, which `install.test.sh` and the regression fixture both source. #342 rebases onto the move — user (Q2, recommended, accepted).
- Regression fixtures are contained. They run through a nested `tests/run.sh` under the test's own TMPDIR. PATH holds only recording stubs, `rm` first, plus `mkdir`, `git`, `cp`, `ln` and `chmod`. `wrap` and `stub` are redefined to record. The sandbox cases use link mode. The tests also run as root — user (Q3, recommended, accepted).
- One new `tests/temp-safety.test.sh` holds both regression tests: the runner test loops over TERM, HUP and INT, and one case covers a temp failure inside `$(new_repo)`. This avoids the add/add conflict on `tests/run.test.sh` with #296 and #342 — user (Q4, recommended, accepted).
- `reset_home` replaces the 15 `rm -rf "$HOME"` sites only. It refuses and stops the file unless `HOME` is non-empty and under `$d`, and `$d` is under `$ORCA_TEST_TMP` and still a directory. Lines :210 (`$d/cfg`), :653, :655 and :845 keep their own removals — user (Q5, recommended, accepted).
- A short new paragraph in README Contributing, after line 173, says what guards the real HOME — user (Q6, recommended, accepted).
- `skip_specs: true`: no spec delta — user (Q7, recommended, accepted).
- run.sh checks its own `mktemp -d`. On failure it prints `run.sh: mktemp -d failed` on stderr and exits 1 before any file runs — user (readback 1, confirmed via the orchestrator).
- run.sh runs each file in its own process group with stdin from `/dev/null`. On a signal it stops the file's group, then removes `$root` and exits 128+signal — user (readback 2, confirmed via the orchestrator).
- lib.sh refuses to start (FAIL line, exit 1) unless `$TMPDIR` is an existing directory — user (readback 3, confirmed via the orchestrator).
- The helper is `temp_dir <var>` in lib.sh. It assigns by name with `printf -v`, checks the result is non-empty, a directory and under `$ORCA_TEST_TMP`, and otherwise stops the file. It is used at every test site, in `new_repo` and in `sandbox` — user (readback 4, confirmed via the orchestrator).
- `sandbox`'s HOME check is part of building the sandbox and stops the file. `guard` also rejects an empty `$d` and ends the case with a FAIL — user (readback 5, confirmed via the orchestrator).
- The change path is `openspec/changes/orca-347-test-temp-safety` — user (readback 6, confirmed via the orchestrator).
- run.sh also stops a finished file's leftover group before it removes that file's temp dir, so a background child the file left can never outlive its temp dir — propose, following Q1.
- Case 5 uses a `mktemp` result outside the fixture's root but inside the test's TMPDIR, not an empty one. An empty `$d` would point `new_repo`'s two redirects at `/repo`, which a regression running as root could write — propose, narrowing Q4 to keep Q3's containment.
- Case 7 checks the tree, so a new unchecked `$(mktemp` fails the suite — propose, enforcing the issue's Done-when item 3.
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
- The `test-affected` fork bomb is fixed in this change — user (2026-12-14, handoff decision 4).
- Every existing case 7 allow-list entry stays as narrow as now — user (2026-12-14, handoff decision 5).
- Until the fork-bomb fix lands, nobody runs `orca-lc test-affected` on this branch, and every test run before it is the gate only (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`, because of #259). That is why tasks group 9 starts with it — user (2026-12-14, handoff binding constraint).
- `tests/run.sh` never runs an argument whose name does not end in `.test.sh` — user (2026-12-14 grilling Q1, recommended, accepted).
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
- The run.sh refusal comes first in group 9. The `orca-lc` on PATH is the installed stable copy, so on this branch only run.sh stops the fork bomb — propose, following handoff decision 4.
- run.sh also checks the name of each file's real path, so a `*.test.sh` symlink to a non-test file is refused — propose, following Q1.
- `safe_rm` returns 0 for a path that does not exist, refuses an argument that is itself a symlink, and refuses a marker that is a symlink — propose, following handoff decisions 2 and 3.
- `ORCA_TEST_REAL_HOME` is always run.sh's own HOME and overwrites any inherited value. A nested run.sh therefore records the outer sandbox HOME, and containment protects the real one there — propose, following the sixth accepted point.
- The harness rule in case 7 covers any `rm` with a `$` in its arguments, not only `rm -rf "$<var>"`, so `rm -r` and `rm -f` cannot slip past it — propose, following handoff decision 5.
- The new regression cases (task 9.4) are written and seen failing before their fixes, as the first cases were — propose, following the first round's order.

### 2026-12-14: PR #350 local review

User decisions taken after PR #350's local review, and what propose settled to carry them out.

- proposal.md and design.md match what was built, and every superseded passage leaves their body. The design reads as one current text — user (PR #350 local review, 2026-12-14).
- Left out this time: rm-failure handling, guard's `$d` check, and the suggested simplifications — user (PR #350 local review, 2026-12-14).
- The gap between `safe_rm`'s checks and its `rm` is recorded as a risk. It is accepted and not fixed in this change; see "The gap between `safe_rm`'s checks and its `rm`" under Risks — user (PR #350 local review, 2026-12-14).
- `safe_rm` checks "strictly under the base" before "is or holds the real HOME". Both refuse and every check runs before any `rm`; the order only picks the reason, and it lets case 9 pin the root-equals-base edge — apply (task 9.6), accepted by the user (PR #350 local review, 2026-12-14).
- Case 7's HOME matcher also flags `~` and the `${HOME…}` operator forms (`${HOME:-…}`, `${HOME:?…}` and the rest), followed by any run of `/`, `.`, `*` and quotes. Its samples gain `rm -rf "${HOME:?}"/` and `rm -rf ~` to flag, and `rm -rf ~/.claude` to pass — apply (task 9.4), accepted by the user (PR #350 local review, 2026-12-14).
- run.sh refuses to start when `${TMPDIR:-/tmp}` does not resolve: `run.sh: TMPDIR is not an existing directory: <dir>`, exit 1 — apply (task 9.7), accepted by the user (PR #350 local review, 2026-12-14).

### 2026-12-14: PR #350 local review round 2

The user picked the recommended fix for each finding below. Propose settled how to carry them out.

- Risks records that gate.test.sh's `signal_gate` on main keeps the old pattern, and #351 follows it up; #347 does not touch that file — user (PR #350 local review round 2, 2026-12-14).
- design.md states what a stop leaves. A file's own end keeps its pass or fail result. A run a signal interrupts exits 128+signal — user (PR #350 local review round 2, 2026-12-14).
- Four text fixes ride along:
  - design.md no longer says `temp_dir`'s dirs are never deleted one by one;
  - the `$(new_repo)` count is now 43 calls in 23 files;
  - temp-safety.test.sh's long header line is rewrapped.

  — user (PR #350 local review round 2, 2026-12-14).
- The round's other suggestions stay as they are, as the user chose in round 1 — user (PR #350 local review round 2, 2026-12-14).
- Case 6's overrun KILL of run.sh's own group stays as it is in #347, and Risks records its window. It is not narrowed here: it needs a better solution, which Urgent follow-up #352 owns — user (PR #350 local review round 2, 2026-12-14).

### 2026-12-15: Excalimbito's PR #350 review

- #351 (gate.test.sh's `signal_gate`) and #352 (temp-safety case 6's bounded waits and overrun KILL) stay separate tickets; nothing of theirs is folded in here — user (Excalimbito's PR #350 review, scope, 2026-12-15).
- `testFiles` leaves this change for #301: `bin/orca-lc`, orca.example.json, README's config rows, docs/daily-use.md and base.test.sh cases 15-17 go back to base. run.sh skips a non-test file, uncounted, with `SKIP: <file> is not a test file`, `<file>` as given; a run whose every named file was skipped passes, and a bare run that finds no test file still fails — user (Excalimbito's PR #350 review, suggestion `testFiles`, option D, 2026-12-15).
- Nothing waits on a timer or a timeout; an error is handled where it happens and signals back. run.sh's stop is `kill -KILL %%` at once, then `wait`: no TERM first, no poll, no bound, no give-up, so `stop_running` goes and `keep_root` stays only for refusals. gateTimeoutMin and roleStartTimeoutMs are left alone — user (Excalimbito's PR #350 review, timer rule, 2026-12-15).
- The per-file `bash -c` wrapper, started under `set -m`, is the group's anchor: it runs the test, a signal to its group makes it KILL its group at once, and its last act is `kill -KILL 0`. run.sh signals only through `%%`, never by a saved pid; the post-wait `kill -0`, `pid` and the polls go — user (Excalimbito's PR #350 review, blocker 1, 2026-12-15).
- Case 13 and its overrun KILL go, and so does `kill_child`. Case 6's signal and overrun KILL are #352's, and gate.test.sh's `signal_gate` is #351's — user (Excalimbito's PR #350 review, blocker 2, 2026-12-15).
- `stop_file` sends `kill -KILL -- "-$$"`, and run.sh refuses to start when TERM is ignored on entry; only TERM is checked — user (Excalimbito's PR #350 review, should fix 1, 2026-12-15).
- Every `*.test.sh` carries one identical guard line, `[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ]`, printing `run via tests/run.sh`, then `return 1 2>/dev/null || exit 1`. It replaces install-keep's and install-config-dir's guards, and case 7 fails a file without it. No PreToolUse hook — user (Excalimbito's PR #350 review, should fix 2, 2026-12-15).
- run.sh has one handler for HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS: KILL via `%%`, `wait`, delete the root, exit 128+signal, repeats ignored. There is no EXIT trap: any other death keeps the root — user (Excalimbito's PR #350 review, should fix 3, option C, 2026-12-15).
- should fix 4 needs no fix or test of its own: run.sh keeps no pid — user (Excalimbito's PR #350 review, should fix 4, 2026-12-15).
- The claims of run.sh's stop comment, "Stopping a file", `stop_file`, proposal.md's Out of scope and README's paragraph each give the reason they now hold; a process that starts its own group or session is #354's — user (Excalimbito's PR #350 review, should fix 5, 2026-12-15).
- One shared check in install-lib.sh refuses a HOME or `CLAUDE_CONFIG_DIR` outside `$d`, the real HOME or a dir above it, with the same messages. A config dir that does not exist yet resolves through its nearest existing parent, and a `.` or `..` after it is refused. Case 11 gains the `CLAUDE_CONFIG_DIR` rows — user (Excalimbito's PR #350 review, should fix 6, 2026-12-15).
- run.sh's mktemp checks get a test with a stub `mktemp` in three shapes, and the stop before the delete gets a test with a recording `rm` that asks the running file whether it still lives. Each is shown failing on Excalimbito's mutation — user (Excalimbito's PR #350 review, should fix 7, 2026-12-15).
- should fix 8 is answered by the timer rule: the poll is gone — user (Excalimbito's PR #350 review, should fix 8, 2026-12-15).
- Case 7 keeps the `$(mktemp` rule, adds the backtick form and the guard-line check, and drops the home-rm and harness-rm rules, the tracker and the samples, each only if a behaviour test catches its mutations. README says only what is checked; deletes through `safe_rm` stay an authors' rule — user (Excalimbito's PR #350 review, suggestion case 7, option A, 2026-12-15).
- The TERM refusal probes with a child bash that sends itself TERM, since bash 3.2's `trap -p` prints nothing for a signal ignored on entry — propose, following should fix 1.
- Each signal name is trapped on its own after `kill -l` knows it, so a name one platform lacks sets no trap and prints nothing — propose, following should fix 3.
- The anchor refuses to run a file unless `kill -0 -- -$$` finds its own group, and the file counts as a FAIL — propose, following blocker 1.
- The anchor runs the test in the background and waits, and the test's subshell runs `trap - INT QUIT` first — propose, following the timer rule.
- run.sh's checks run in this order: a missing file is a counted FAIL, then a non-test name is skipped. The summary adds `, K skipped` when K is above 0 — propose, following suggestion `testFiles`.
- The guard line is each file's first line that is neither blank nor a comment, so header comments stay first — propose, following should fix 2.
- Only `CLAUDE_CONFIG_DIR` may name a dir that does not exist yet, since install.test.sh :154, :163, :392 and :474 need it; HOME must exist — propose, following should fix 6.
- Case 11's `CLAUDE_CONFIG_DIR` rows are `$d/x/../..`, `$d/y/../..` without `y`, the symlink out, the fake real HOME and a missing `$d/cfg` — propose, following should fix 6.
- The new tests are cases 14-17; the fixture's readiness reaches the test through a fifo read until `ready` or EOF, never a bound, and case 13's number is not reused — propose, following should fix 7 and the timer rule.
- Case 14 has no empty-output shape: under `rr=$root` it would write `/.orca-test-dir` as root — propose, following should fix 7.
- The mutation list for case 7's dropped rules is tasks 12.10 — propose, following suggestion case 7.
- The changed requirements are written in proposal.md's `## Requirements`, because the change has `skip_specs: true` — propose, following the handoff.
- Decision lines that a later decision replaced are removed, not marked — propose, following the handoff ("do not add history").

## Risks

- **`set -m` portability.** `run_gate` already relies on `set -m` and group kills on Linux, macOS bash 3.2 and Git Bash. bash ≥3.1 has `printf -v`. On bash 5.3 and 3.2 (scratch), `%%` is valid right after `&`, and `kill %%` after `wait` says `no such job`. Git Bash and macOS were not run.
- **stdin.** Test files now read stdin from `/dev/null`. Under `orca-lc gate` they already did; only a bare `tests/run.sh` at a terminal changes.
- **A process in uninterruptible sleep.** A KILL is pending until a member in D state finishes its syscall. `wait` returns when the anchor dies; the stuck member may outlive run.sh's delete of the file's dir for that one syscall.
- **A finished job not yet reported.** On bash 5.3, `kill %%` on a job bash has reaped but not reported uses the stored group id. Reaching a stranger in that window would take the group id being handed out again between bash's reap and the next command.
- **bash 3.2 keeps INT ignored.** On 3.2, `trap - INT` in the test's subshell does not undo the ignore bash gives a background command, so test processes there start with INT ignored. The only test that needs INT at its default, gate.test.sh's (:75-83), sets it with `env --default-signal=INT`.
- **The anchor KILLed alone.** A KILL sent to the anchor's pid alone, by something outside run.sh, ends it while the test runs on; run.sh then deletes the file's dir under it. The guard and `temp_dir` stop the file at its next temp step.
- **Processes outside the group.** The group KILL does not reach a process that left the group: a `setsid` (`gate.test.sh:59`), or `orca-lc gate`'s own `set -m` group (`bin/orca-lc:159`). #354 owns it. `run_gate`'s trap forwards to its group, and the `setsid` tests clean up after themselves.
- **A run.sh killed outside its list.** An unlisted signal or a KILL to run.sh keeps the root in TMPDIR. The anchor still KILLs its group when the test ends.
- **Orphans after a group KILL.** The test's subshell and its children are reaped by init or a subreaper, not by run.sh. Case 6's "already gone when run.sh has exited" relies on that reaping being prompt; 600 scratch runs on bash 5.3 and 3.2 left no zombie.
- **Outside run.sh.** `stop_file` in an interactive shell that sourced lib.sh by hand, with `ORCA_TEST_*` set, KILLs that shell's group when the shell leads it.
- **Rebase cost.** #342 rebases onto the move and onto run.sh's process-group logic, and #296 onto the signal handling.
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
- **#342's job dirs.** A parallel runner that deletes its job dirs with a bare `rm` breaks the authors' rule, and case 7 catches it only while the harness rule stays. #342 must use `safe_rm` and mark each job dir.
- **`signal_gate` on main.** Case 6's pattern came from `signal_gate` in gate.test.sh. That function still sends a TERM to the recorded pid it finds alive 3s after its signal (`kill "$(cat "$pf")"`), with no check that the pid is still the fixture's. On a host that hands pids out again quickly, it could reach a process outside its fixture. #347 does not touch gate.test.sh; follow-up issue #351.
- **The overrun KILL.** On overrun, case 6 KILLs run.sh's group right after a `kill -0` found run.sh alive. Bash reaps a finished background job on its own, so the KILL could reach a stranger's group only if run.sh ended between those two builtins and its group id were handed out again at once. #347 leaves it as it is; it is open in follow-up #352, which owns a better solution.
