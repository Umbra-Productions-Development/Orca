Line numbers are as of this change's base branch, the same lines issue #347 cites.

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
- Building the sandbox stops the file through `stop_file` when any of these fails: the `mkdir -p "$d/bin" "$d/home"`, the `git clone`, the `rm -rf` of the clone's copied dirs, or the `cp -R`.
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

It replaces the 15 sites:

| Line | Today | Becomes |
|---|---|---|
| :210 | `rm -rf "$HOME" "$d/cfg"; mkdir "$HOME"` | `reset_home; rm -rf "$d/cfg"` |
| :312, :702, :786, :791, :809, :828, :844, :909 | `rm -rf "$HOME"; mkdir "$HOME"` | `reset_home` |
| :371, :785, :789, :799, :827, :883 | `rm -rf "$HOME"; mkdir -p "$C…"` | `reset_home; mkdir -p "$C…"` |

These stay as they are, since everything above them now comes from a checked sandbox:

- `rm -rf "$T"` at :653 and :655, where `T` is `$C/skills/<name>`;
- `rm -rf "$C/skills"` at :845.

The `links_ok` probe uses `temp_dir _p`.

## Regression tests (`tests/temp-safety.test.sh`)

### Containment

These rules keep a regression from ever reaching the real `rm` or a path outside the test's own TMPDIR:

- Every fixture and stub lives under the test's own `$TMPDIR`. Each fixture runs through a nested `"$ORCA_SRC/tests/run.sh"`, so a `stop_file` kill ends only that fixture's group.
- Every nested run.sh starts with `$TMPDIR/rmonly` first on PATH. It holds a recording `rm` that appends its arguments to the log and deletes nothing. Even run.sh's own cleanup of its root never reaches the real `rm`; the outer runner removes the leftovers with the test's TMPDIR.
- After sourcing `lib.sh` (and `install-lib.sh`), each fixture body sets `PATH` to `$TMPDIR/stubs` alone. That directory holds:
  - recording `rm`, `mkdir`, `git`, `cp`, `ln` and `chmod`;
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

## Decisions

- When a temp step fails, the whole test file stops. This covers `mktemp` failing or giving an empty or non-directory result, a sandbox that cannot be built, and a failed HOME check. run.sh runs each file as its own process group, and the helper TERMs that group, which works inside `$(new_repo)` and `$(stale_repo)` too — user (Q1, recommended, accepted).
- `sandbox`, `one`, `both`, `wrap`, `stub`, `guard`, `inst` and the HOME helper move, with what they need, to a sourced `tests/install-lib.sh`, which `install.test.sh` and the regression fixture both source. #342 rebases onto the move — user (Q2, recommended, accepted).
- Regression fixtures are contained. They run through a nested `tests/run.sh` under the test's own TMPDIR. PATH holds only recording stubs, `rm` first, plus `mkdir`, `git`, `cp`, `ln` and `chmod`. `wrap` and `stub` are redefined to record. The sandbox cases use link mode. The tests also run as root — user (Q3, recommended, accepted).
- One new `tests/temp-safety.test.sh` holds both regression tests: the runner test loops over TERM, HUP and INT, and one case covers a temp failure inside `$(new_repo)`. This avoids the add/add conflict on `tests/run.test.sh` with #296 and #342 — user (Q4, recommended, accepted).
- `reset_home` replaces the 15 `rm -rf "$HOME"` sites only. It refuses and stops the file unless `HOME` is non-empty and under `$d`, and `$d` is under `$ORCA_TEST_TMP` and still a directory. Lines :210 (`$d/cfg`), :653, :655 and :845 keep their own removals — user (Q5, recommended, accepted).
- A short new paragraph in README Contributing, after line 173, says the suite deletes and recreates its sandbox HOME and what guards the real one — user (Q6, recommended, accepted).
- `skip_specs: true`: no spec delta — user (Q7, recommended, accepted).
- run.sh checks its own `mktemp -d`. On failure it prints `run.sh: mktemp -d failed` on stderr and exits 1 before any file runs — user (readback 1, confirmed via the orchestrator).
- run.sh runs each file in its own process group with stdin from `/dev/null`. On TERM, HUP or INT it TERMs the file's group, KILLs it after 10s if anything is left, waits until it is gone, then removes `$root` and exits 128+signal — user (readback 2, confirmed via the orchestrator).
- lib.sh refuses to start (FAIL line, exit 1) unless `$TMPDIR` is an existing directory — user (readback 3, confirmed via the orchestrator).
- The helper is `temp_dir <var>` in lib.sh. It assigns by name with `printf -v`, checks the result is non-empty, a directory and under `$ORCA_TEST_TMP`, and otherwise stops the file. It is used at every test site, in `new_repo` and in `sandbox` — user (readback 4, confirmed via the orchestrator).
- `sandbox`'s HOME check is part of building the sandbox and stops the file. `guard` also rejects an empty `$d` and ends the case with a FAIL — user (readback 5, confirmed via the orchestrator).
- The change path is `openspec/changes/orca-347-test-temp-safety` — user (readback 6, confirmed via the orchestrator).
- run.sh also stops a finished file's leftover group before it removes that file's temp dir, so a background child the file left can never outlive its temp dir — propose, following Q1.
- Case 5 uses a `mktemp` result outside the fixture's root but inside the test's TMPDIR, not an empty one. An empty `$d` would point `new_repo`'s two redirects at `/repo`, which a regression running as root could write — propose, narrowing Q4 to keep Q3's containment.
- Case 7 checks the tree, so a new unchecked `$(mktemp` or bare `rm -rf "$HOME"` fails the suite — propose, enforcing the issue's Done-when items 3 and 5.
- The move to `install-lib.sh` lands verbatim in its own commit before any behaviour change, so the review and #342's rebase see a pure move — propose.
- `install.sh`'s unchecked `mktemp` calls (:106, :213, :235, :471) stay out of scope. They are product code, not the suite, and go to the orchestrator as a follow-up — propose.

## Risks

- **`set -m` portability.** `run_gate` already relies on `set -m` and group kills on Linux, macOS bash 3.2 and Git Bash. bash ≥3.1 has `printf -v`.
- **stdin.** Test files now read stdin from `/dev/null`. Under `orca-lc gate` they already did; only a bare `tests/run.sh` at a terminal changes.
- **TERM ignored.** A test that ignores TERM delays a stop by up to 10s, then gets KILLed. No test traps TERM, HUP or INT today.
- **Processes outside the group.** The group kill does not reach processes that left the group: a `setsid`, or `orca-lc gate`'s own `set -m` group inside gate tests. `run_gate`'s trap forwards to its group, and the `setsid` tests clean up after themselves.
- **Outside run.sh.** `stop_file` falls back to `exit` when the file is not its own group, so a stop inside `$(...)` would then end only the substitution. lib.sh already refuses to start without run.sh's `ORCA_TEST_TMP`.
- **Rebase cost.** #342 rebases onto the move and onto run.sh's process-group logic, and #296 onto the signal handling.
