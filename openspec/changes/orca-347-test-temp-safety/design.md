This is the design as built, with the decisions from Excalimbito's PR #350 review (2026-12-15), the fixes from the proposal reviews of the same day, and the user's three calls of 2026-12-15 carried in: the anchor's handshake on its pipeline's own pipe, the wrap hand-off, and one shared stub writer. It describes one current design: where a later decision replaced an earlier one, only the current form appears below. "Decisions" at the end lists the decisions in force, each with who made it. Line numbers marked "base" are this change's base branch, the lines issue #347 cites. The others are this branch's as of 2026-12-15; the guard line moves most test files' lines down by one or two.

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

1. It refuses to start when TERM is ignored on entry: `run.sh: TERM is ignored on entry; not started`. The check is a captured probe: `[ "$("$BASH" -c 'kill -TERM $$; echo ignored' 2>/dev/null)" = ignored ]`. The child inherits run.sh's dispositions, so it prints `ignored` only when TERM is ignored. The capture matters: run as a plain command, with only the child's stderr dropped, the probe makes run.sh print a `Terminated` job-status line on every run (scratch, bash 5.3 and 3.2). `trap -p TERM` cannot tell, because bash 3.2 prints nothing for a signal ignored on entry. Only TERM is checked: INT is ignored for any background start without job control, and HUP under `nohup`, and both are legitimate.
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
  - case code's own fixtures, such as handoff.test.sh's `rm -rf "$nf"` (:61 and :101). See "Harness deletes".

### Temp root

- run.sh runs `root=$(mktemp -d)` and checks the result:
  - it is non-empty, a directory, and resolves; otherwise `run.sh: mktemp -d failed`;
  - its resolved path lies strictly under `base`; otherwise `run.sh: mktemp -d gave a dir outside <base>: <root>`.

  Each failure exits 1 before any file runs, and deletes nothing (case 14).
- From there on, `root` is the resolved path, exported as `ORCA_TEST_ROOT`.
- run.sh marks the root (table above).
- There is no EXIT trap. run.sh deletes the root, with `safe_rm "$root" "$base" || keep_root`, in exactly two places: at the normal end, and in the signal handler once it has KILLed the running file's group and reaped its anchor (see "Stopping a file"). Any other end of run.sh keeps the root in TMPDIR. A file's dir and the root go only after `wait %%` has reaped the file's anchor, and the anchor ends only by a KILL of its whole group, so nothing is deleted under a file that still runs, unless the anchor alone gets a KILL, or a signal it does not trap such as IO, PWR or STKFLT, from outside run.sh (the OOM killer, for one; Risks, "The anchor KILLed alone").
- `keep_root` prints `run.sh: kept <root>` on stderr and exits 1. A refused delete in run.sh ends in it, and so does a failed mark of a file's dir. Nothing more runs, and nothing is deleted. Both lines, `safe_rm`'s refusal and `keep_root`'s, reach run.sh's stderr at the normal end and in the signal handler alike (cases 12 and 21).

### Only test files

run.sh checks each named file before `bash -n`, and skips one that fails the check without ever sourcing it. See "The fork bomb".

### One process group per file: the anchor

For each file, run.sh makes `$root/<n>` and marks it. It then starts the file's anchor, a `bash -c` wrapper, the way `run_gate` in `bin/orca-lc` starts the gate:

- `set -m`
- `ORCA_TEST_TMP="$root/<n>" "$BASH" -c '<anchor>' _ "$here/lib.sh" "$rp" "$root/<n>.ok" "<signal list>" </dev/null &`
- `set +m`
- `wait %% 2>/dev/null`

`$rp` is the file's real path, which run.sh reads before its name check, so the anchor sources the same file from its temp dir. run.sh keeps no pid: `%%` names the anchor in the job table. `set -m` gives three things:

- The anchor leads its own process group, so the group id is its pid. `$$` in the test file is the anchor's pid too, since `$$` in a subshell is the parent shell's. Every case subshell, every `$(...)` and every child the file starts is in that group, unless it moves itself out (#354).
- The anchor starts with INT and QUIT at their default when run.sh itself has them there. A job started without `set -m` ignores both, and so do its children. `set -m` does not undo an ignore that run.sh inherited: a run.sh started with `&` by a script without job control gets both ignored, and so does every file it runs, on 5.3 and 3.2 (the second proposal review, scratch). The callers in this repo start it with both at their default: `orca-lc gate` under `set -m` (`bin/orca-lc:159`), test-affected in the foreground, and case 6 under `set -m`.
- stdin is `/dev/null`, so a file in a background group never stops on a terminal read. `run_gate` already gives `run.sh` `/dev/null`.

The anchor's first line binds its four arguments to readonly names that no test uses: `readonly _anchor_lib=$1 _anchor_file=$2 _anchor_ok=$3 _anchor_sigs=$4`. The test is sourced in a subshell of the anchor, the same one that writes the marker after it, so it could change either kind of name there: a top-level `set --` would replace `$1`–`$4`, and a plain name such as `ok` is one a test may assign. Only the marker path is read after the test is sourced; the lib and file paths are expanded before the file they name runs, and the signal list is never read inside the test's subshell. readonly holds in that subshell too: an assignment to one of the names stops the test at that line with bash's `readonly variable` error, so the file counts as a FAIL, and `unset` or `local` is refused and the value stays (scratch, 5.3 and 3.2). The prefix follows lib.sh's `_temp_dir_` locals. Case 23 shows both halves: a test's top-level `set --` leaves the marker where run.sh looks for it, and an assignment to `_anchor_ok` stops the test and writes nothing where it pointed.

The anchor does, in order:

1. **It checks that it leads its group:** `kill -0 -- -$$`. A group with that id exists only if the anchor made it, since a process can join only a group that exists or one whose id is its own pid. Otherwise it prints `run.sh: <file> got no process group of its own; not run` and exits 1, so its `kill -KILL 0` can never reach run.sh's caller. The file then counts as a FAIL. Case 25 shows it.
2. **It traps each listed signal with `kill -KILL 0`**: its own group, itself included. It catches the signals rather than ignoring them: a subshell resets a caught signal to its default, so the test gets the default dispositions back.
3. **It runs the test as the right side of a foreground pipeline, with a watcher on the left, and starts the test only once the watcher has set its traps:**

   ```
   { { for _s in $_anchor_sigs; do trap 'kill -KILL 0' "$_s"; done
       echo ready
       while printf '%0511d\n' 0; do :; done
       kill -KILL 0
     } | {
       read -r _ || { echo "run.sh: $_anchor_file: its watcher ended before the test started; not run" >&4; exit 1; }
       ( trap : EXIT; . "$_anchor_lib"; cd "$TMPDIR" || exit 1; . "$_anchor_file"; [ "$fails" = 0 ] && : > "$_anchor_ok" ) </dev/null >&3 2>&4 3>&- 4>&-
       exit
     }
   } 3>&1 4>&2 2>/dev/null
   ```

   - **The handshake runs on the pipeline's own pipe.** The watcher sets a `kill -KILL 0` trap for each listed signal, then writes `ready`. The test side reads it before it starts the test. A watcher that ends before `ready` closes the pipe's only write end, so the test side's `read` gets EOF. It prints `run.sh: <file>: its watcher ended before the test started; not run` on run.sh's stderr and exits 1: the test never runs and the file counts as a FAIL (case 20). A fifo would not do: each side's open blocks until the other side opens, so a side KILLed alone before its open would leave the other blocked with no end. The pipeline's pipe exists before either side starts, so either side's death shows to the other as EOF or as a failed write.
   - **The watcher's write loop ends the file.** After `ready`, the watcher writes in a builtin loop until the pipe is full and its write blocks. When the test ends, the test side exits, and with it goes the pipe's only read end. The blocked write then fails and the watcher gets PIPE, one of the listed signals, whose trap KILLs the group, the anchor included. When PIPE was ignored on entry, its trap cannot be set: the failed `printf` ends the loop and the `kill -KILL 0` after it KILLs instead. That line also covers a write that another signal interrupts before its trap runs (`write error: Interrupted system call` in scratch).
   - **INT and QUIT stay at their default for the test, on bash 3.2 too, when run.sh has them there** (see `set -m` above). A pipeline element is not a background command. bash 3.2 ignores INT and QUIT in a background command started without job control, and there `trap - INT QUIT` cannot undo it; every process the test execs would inherit the ignore. Under a background-and-wait anchor, case 6's INT round got exit 0 instead of 130 on 3.2 (proposal review, should fix 1). As a pipeline element it gets 130 on 5.3 and 3.2 (scratch), and a test that traps INT itself still runs its trap (scratch, 5.3 and 3.2, the handshake anchor).
   - **The watcher makes the KILL immediate for INT.** Bash runs the anchor's own trap only after the pipeline returns, but a signal interrupts the watcher's loop at once and its trap KILLs. For every listed signal but INT, the test side, a subshell with the default dispositions, dies of the signal too, so the pipeline returns and the anchor's own trap KILLs at once even without the watcher's. INT is the exception: bash waiting on a foreground child that caught or ignored INT carries on, so the test side outlives it, and without the watcher's trap such a test runs on to its end (scratch, 5.3 and 3.2: a caught INT in the second proposal review, an ignored one in propose's runs). With it, an INT to the group makes the watcher KILL the group at once, the anchor included, while that test runs on. The handshake makes this hold from the test's first line. A test that traps INT and sends INT to its own group, as its first act or after a spin, never ran on in 200 runs on each version, half of them with PIPE ignored on entry (scratch). Without the handshake, the first-act shape ran on in 8 of 40 runs on 5.3 and 6 of 40 on 3.2.
   - **The anchor's trap holds the anchor until that KILL.** Without it, the anchor dies of the signal's default and run.sh's `wait %%` can return while the watcher's KILL is still to come. The anchor's trap also covers the moments before and after the pipeline.
   - **Only the watcher writes to the pipe, and only the test side reads it.** The test's stdin is `/dev/null`, its stdout and stderr are run.sh's, passed as fds 3 and 4, and the test gets neither fd 3 nor fd 4. So neither the test nor anything it leaves holds either end of the pipe, and a test may use those fd numbers itself. The test side's `exit` ends it as soon as the test's subshell ends.
   - **The pipeline's stderr is `/dev/null`.** No `Killed` or `Terminated` job-status line about the test's subshell or the watcher reaches the output.
   - **The test's subshell traps EXIT with `:`.** The trap does nothing and is not a cleanup: it stops bash's exec of the subshell's last command. bash 5.2.15 execs a test file's last command in place of the subshell when that line is `a; <external command>`, such as `echo plain; sleep 1` or `x=1; sleep 1`. The subshell then ends with that command, `[ "$fails" = 0 ] && : > "$_anchor_ok"` never runs, and the file counts as a FAIL with no failed assert. With an EXIT trap set, bash must run the trap at the subshell's end, so it does not exec. In the container, five such shapes failed on 5.2.15 without the trap and pass with it; no test file ends that way today. A test that sets its own EXIT trap replaces this one and keeps the same effect; a `$(...)` or `( … )` inside the test does not run it.
4. **Its last act is `kill -KILL 0`.** Whatever the file left behind in its group ends with the anchor. There is nothing to wait for and no grace to give: run.sh owns every temp dir, so a test has nothing of its own to clean up. At a file's own end the watcher's PIPE trap usually KILLs first; this line stays for a watcher KILLed alone after `ready` (Risks).

run.sh's `wait %% 2>/dev/null` drops stderr too, so no job-status line about the anchor reaches the output either. The redirection sits on `wait` itself, a builtin, never on a `{ …; }` group around it. A trap handler inherits the redirections of a compound command the signal interrupts, so under `{ wait %%; } 2>/dev/null` the handler's own `safe_rm: refused …` and `run.sh: kept <root>` went to `/dev/null`. bash undoes a builtin's redirection before it runs the trap, so the handler writes on run.sh's own stderr (scratch, 5.3 and 3.2, the third proposal review). Case 21 shows it.

The rule holds for every command run.sh can be inside when a signal lands, not only its waits: in run.sh and in every function it calls, `safe_rm` and `resolve_dir` among them, a redirection sits only on a builtin or an external command, never on a function call, a `{ …; }` group, a loop or any other compound command. An external command's redirection is set up in its own process and never touches run.sh's fds. A function call is a simple command too, but bash keeps its redirection in force for the whole body: a signal that lands inside `f 2>/dev/null` runs the handler with stderr at `/dev/null`, whether a builtin or an external command inside `f` sent it (the fifth proposal review, S7, scratch, 5.3 and 3.2). No function call in the run.sh this design describes, or in safe-rm.sh, carries a redirection. `safe_rm` reads its marker's token with `read -r … 2>/dev/null < <marker>`. Under the group form, `{ read -r … < <marker>; } 2>/dev/null`, a TERM that landed at the marker's open, in a file's own delete, sent both of the handler's lines to `/dev/null` (the fourth proposal review, S6, strace on 5.3). The simple form keeps a failed open just as quiet.

The job-status lines stay hidden, with one exception. A listed signal that reaches run.sh just as the anchor dies can make bash report the dead anchor, `<pid> Killed …`, on run.sh's own stderr before the handler's first command, outside every redirection run.sh holds. It showed in about 1 run in 100 (the fourth proposal review, S5) and is cosmetic: the handler still deletes the root and exits 128+signal. See Risks, "A finished job not yet reported".

After the anchor has gone:

1. `safe_rm "$root/<n>" || keep_root`.
2. Without `$root/<n>.ok`, run.sh prints `  FAIL: failed asserts, or exited before its end`.

### Stopping a file

run.sh signals a file only through the job table, `%%`. `%%` names the anchor from its start until its job leaves the table; after that bash answers `no such job`, so a stop between two files, or before the first, sends nothing. The job leaves at run.sh's `wait %%` for it, or, on bash 5.3.20, at bash's next fork after that wait. From bash's reap of the anchor until then, `%%` names the dead anchor's group id (Risks, "A finished job not yet reported" and "A job kept after `wait %%`"). While the anchor is alive its group has a member, so the group's id cannot be handed out again, and run.sh's signal reaches the file's own group. run.sh starts no other job, so `%%` never names anything else.

Both of run.sh's waits name the job: `wait %%`, never a bare `wait`. bash reaps a child in its SIGCHLD handler, and a job reaped before the `wait` that would report it stays in the job table with its stored group id. A bare `wait` leaves it there, and a later `kill %%` sends to that stored id, on bash 5.3 and 3.2 alike (scratch; strace on 5.3 shows the `kill` reaching the old group id and getting `ESRCH`). `wait %%` waits for that job by name and removes it from the table. The window that is left is described under Risks.

The stop is `kill -KILL %% 2>/dev/null`, then `wait %% 2>/dev/null`. It is the same KILL the anchor would send itself: no TERM first, no poll and no bound. A KILL cannot be caught, blocked or ignored, so `wait %%` returns once the anchor is dead.

**Signals.** run.sh traps each of HUP INT QUIT ILL TRAP ABRT BUS FPE USR1 SEGV USR2 PIPE ALRM TERM XCPU XFSZ VTALRM PROF SYS. Not every catchable signal whose default ends a script is listed: IO, PWR, STKFLT and the real-time signals are left at their default, end run.sh, and keep the root. Each name is trapped on its own, as `on_signal <n>`, after `kill -l <name>` confirms the platform knows it, so a name one platform lacks sets no trap and prints nothing. The handler:

1. ignores all 19, so a repeat cannot run it twice (case 22);
2. stops the running file, as above;
3. runs `safe_rm "$root" "$base" || keep_root`;
4. exits 128+signal: HUP 129, INT 130, TERM 143, and so on.

The handler runs inside whatever function the signal interrupted, and bash's locals are dynamic: a local of that function hides run.sh's own name of the same spelling. A signal at a file's own delete, `safe_rm "$root/<n>"`, runs the handler inside `safe_rm`. So `safe_rm`'s locals carry a `_safe_rm_` prefix, as `resolve_dir`'s and `temp_dir`'s do, and no function run.sh calls makes `root` or `base` local. With plain names, the handler's `$base` read `safe_rm`'s own `base`, which defaults to `ORCA_TEST_ROOT`: the root's delete was refused as `is not strictly under <root>`, and run.sh exited 1 (the fourth proposal review, should fix D; scratch, 5.3 and 3.2). Case 24 shows it.

The handler writes on run.sh's own stderr, since no function call or compound command run.sh can be inside when the signal lands carries a redirection (above). A refused root delete therefore prints `safe_rm: refused <root>: <reason>` and `run.sh: kept <root>` there and exits 1, as at the normal end (case 21).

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
  - Its locals carry a `_safe_rm_` prefix. run.sh's signal handler can run inside it, and reads run.sh's own `root` and `base` (see "Signals").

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
   - its first line, read with the simple command `read -r … 2>/dev/null <` (see "One process group per file: the anchor"), is exactly `ORCA_TEST_TOKEN` (`its .orca-test-dir holds another token`).

Then it runs `rm -rf -- <resolved dir>` and returns rm's status.

**Why "strictly under the base" comes before the real-HOME checks.** Both checks refuse, and every check still runs before any `rm`. The order only picks the reason printed when a dir fails both. Case 9 puts its fake real HOME inside its root, so the root itself both holds the real HOME and is not strictly under its base. With this order, the root's call pins `is not strictly under`, which proves the root-equals-base edge. The other order would print `holds the real HOME` and hide that edge.

A refusal prints `safe_rm: refused <dir>: <reason>` on stderr and returns 1. `safe_rm` never stops anything itself; each caller decides what a refusal does (see "Harness deletes").

Apart from `rm`, it uses builtins only: `cd -P`, `pwd -P`, `[`, `read` and `case`. It calls `rm` by its bare name, so a recording stub first on PATH intercepts it. That is how the regression fixtures can run it with a PATH of stubs alone.

## `stop_file`, `temp_dir` and the stub writer (`tests/lib.sh`)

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

Under run.sh, `$$` in the test file is the anchor's pid, which is the file's group id. That id cannot be handed out again while the group has a member, and a caller inside the group is one, so the KILL stays in the file's group. `stop_file` assumes such a caller: a process that left the group (#354) and calls `temp_dir` once the anchor and the rest of the group are gone could KILL another group that was handed the id. No test does that. The one KILL ends the test, its subshells, anything it left and the anchor, from inside a `$(new_repo)` or `$(stale_repo)` too. No `.ok` is written, so run.sh counts the file as a FAIL.

Outside run.sh, lib.sh and the guard line keep a file from getting this far. If something still calls `stop_file` there, a caller that leads its own group has that group KILLed; otherwise the KILL fails and `exit 1` ends the shell or subshell that called it.

`stop_file` uses builtins only, because the regression fixtures run it with a stub-only PATH.

### `temp_dir <var>`

It runs `mktemp -d` and accepts the result only when all three hold:

- it is non-empty;
- it is a directory;
- it lies under `"$ORCA_TEST_TMP"/`.

It then assigns the result to `<var>` with `printf -v`. Anything else ends in `stop_file "temp_dir: mktemp -d gave '<value>' (status <n>) under TMPDIR=<dir>"`.

It assigns by name instead of printing because `exit` inside `$(...)` ends only the substitution. Callers that run inside one include:

- 42 `$(new_repo)` calls in 23 files, not counting temp-safety.test.sh, which names it in a fixture and comments;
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

### The stub writer

Apply's first run of task 12.1 never ended: it spun for 4.5 hours in install.test.sh's `t_twice (copy)`. `wrap` baked `$(command -v rm)` into `$d/bin/rm`, and on that host the first `rm` on PATH was a guard script that runs the first `rm` on its own PATH. Inside the sandbox that PATH is `$d/bin` alone, so the guard ran `$d/bin/rm`, which ran the guard again, with no end.

The rule: a stub that the program it handed a call to runs again never hands the call to that program again. It moves on along the caller's PATH and stops loudly when no program is left. One writer in lib.sh writes every stub that hands a call on to a real tool: `wrap_at <file> <name> [<body>]`. Apply picks the final name. It lives in lib.sh because every test file has it there: run.sh's anchor sources lib.sh before each file, and install-lib.sh, install.test.sh and temp-safety.test.sh all write such stubs.

At write time it walks the caller's `$PATH` in order:

- an empty or relative entry is skipped, since the stub runs from another directory;
- each `<entry>/<name>` that is an executable regular file is a candidate, once: an entry whose file is the same file as an earlier candidate (`-ef`, as `/bin/rm` and `/usr/bin/rm` are on a merged-`/usr` system) adds nothing.

lib.sh's own PATH entries come first there, as they did for `command -v`: `$TMPDIR/bin`, then `$ORCA_SRC/bin`, since lib.sh prepends `$ORCA_SRC/bin` at :3 and `$TMPDIR/bin` at :21. The writer writes a `/bin/sh` stub that steps through those candidates:

```
#!/bin/sh
case ${_orca_wrap_<name>-0} in
0) _orca_wrap_<name>=1; export _orca_wrap_<name>; real='<candidate 1>';;
1) _orca_wrap_<name>=2; export _orca_wrap_<name>; real='<candidate 2>';;
*) echo "wrap: <name>: each <name> on the caller's PATH ran the sandbox's <name> again" >&2; exit 126;;
esac
exec "$real" "$@"
```

- **The name must be a shell name.** `<name>` keys the marker `_orca_wrap_<name>`, so it is letters, digits and `_`, not starting with a digit. The writer refuses any other name before it walks PATH: it prints `wrap: <name>: not a shell name` on stderr, writes nothing and returns 1. A run that needs that tool then finds none on its stub PATH and ends in 127, as with no candidate. The writer does not stop the file: case 19 runs at the test's top level, where a stop would end the whole test. Every name in use is one: `INSTALL_CMDS` and the seven sites' tools. Case 19's shape 4 shows the refusal.
- **Any path is one word.** Each candidate goes inside `'…'` with each `'` in it written as `'\''`, so a path holding a `'` is still one word (scratch, 5.3 and 3.2). Case 19's recording `rm` sits in a directory whose name holds a `'`.
- **The first candidate is what `command -v` gave.** Where nothing runs the stub again, the stub does what the baked-in path did.
- **A shim that runs the stub again moves it on.** The shim reaches the stub with the marker set, and the stub hands on to the next candidate. When none is left it prints the 126 line and exits 126, so a loop ends in a loud failure, not a hang.
- **No candidate.** The stub's only branch is `*) echo "wrap: <name>: not on the caller's PATH" >&2; exit 127;;`. 127 is what `inst` already reports as `install.sh exited 127 (a command missing from the sandbox)`.
- **The marker is keyed by the tool's name, not the stub's file.** Copy mode's `ln`, which hands on to `cp`, and the `cp` wrap share `_orca_wrap_cp`. The marker is exported, so it reaches the real tool and every process that tool starts; install.sh's next call of the same tool, from install.sh itself, starts with it unset. A child of the real tool that runs the same name by PATH skips a candidate, or exits 126 when none is left (Risks, "The marker reaches the real tool's children").
- **The body.** It runs `"$real"`. The default is `exec "$real" "$@"`; a site that needs more passes its body as the third argument.
- **Nothing is hard-coded.** The writer names no path and no tool, and the same rule holds whatever shims the caller's PATH has, or none. The sandbox's PATH stays `$d/bin` alone, so install.sh still reaches only the stubs, and the real HOME stays out of its reach.
- **The writer runs no `rm`.** It uses builtins and `chmod`.

**Which names can loop.** A name loops only when the caller's PATH has, ahead of the real tool, a shim that runs the first program of that name on its own PATH. On the host of apply's run that is `rm` alone. The writer does not depend on knowing which: every site uses it, and each of `INSTALL_CMDS` is wrapped the same way.

**The seven sites.** Each baked a `$(command -v <tool>)` path into a stub run on a PATH of stubs:

| Site | Today | With the writer |
|---|---|---|
| install-lib.sh:11 `wrap`, for each of `INSTALL_CMDS` (:32) | `exec "$(command -v <tool>)" "$@"` | `wrap_at "$d/bin/$1" "$1"`; `wrap`'s unused second argument goes |
| install-lib.sh:33-35, copy mode's `ln` | `exec "$(command -v cp)" -R "$@"` after dropping `-s` | `wrap_at "$d/bin/ln" cp '[ "$1" = -s ] && shift; exec "$real" -R "$@"'` |
| install.test.sh:540-541, `t_shasum` | `real=$(command -v sha256sum)`, baked into a `shasum` stub | `wrap_at "$d/bin/shasum" sha256sum` with the `-a 256` check as its body |
| install.test.sh:571-572, `t_symlink_nof` | `real=$(command -v readlink)`, baked into a stub that refuses `-f` | `wrap_at "$d/bin/readlink" readlink` with the `-f` refusal as its body |
| install.test.sh:830-832, `t_crlf_jq` | `$(command -v jq)` and `$(command -v sed)`, both baked into `$d/bin/jq` | a `sed` hand-off in a directory of its own under `$d`, never `$d/bin`, then `wrap_at "$d/bin/jq" jq` with a body that runs `"$real"` and pipes its output to that `sed` |
| temp-safety.test.sh:10, cases 1 and 6 | `real_mktemp` and `real_sleep`, baked into `$k/stubs/mktemp` (:76) and `$k/stubs/sleep` (:104) | `wrap_at "$k/stubs/mktemp" mktemp` and `wrap_at "$k/stubs/sleep" sleep`; the `exec` keeps the pid, so case 6's `$!` still names the `sleep` |
| temp-safety.test.sh:327, case 11 | `$(command -v cat)`, baked into `$k/stubs/cat` | `wrap_at "$k/stubs/cat" cat` |

`t_crlf_jq`'s `sed` stays out of `$d/bin` because install.sh must not find a `sed` there. The exact form at each site is apply's, under one rule: no `$(command -v …)` path is baked into a stub.

**Outside the seven.** base.test.sh:108, leak-check.test.sh:266 and role-sessions.test.sh:212 and :257 bake a `command -v` path into a stub that runs with its own directory ahead of the caller's full PATH, and role-sessions.test.sh:206 copies the `bash` binary. They stay as they are. A shim for `git`, `awk` or `ps` ahead on PATH would loop them the same way; none of those tools has one on the hosts seen.

## The guard line

Each of the 31 `tests/*.test.sh` files has this exact line as its first line that is neither blank nor a comment:

```
[ -n "${ORCA_TEST_TMP:-}" ] && [ "$HOME" = "$ORCA_TEST_TMP/home" ] || { echo "run via tests/run.sh" >&2; fails=1; return 1 2>/dev/null || exit 1; }
```

- It stops the file unless lib.sh has sandboxed HOME. A stray `ORCA_TEST_TMP` export alone does not pass.
- It sets `fails=1`, then `return 1` ends a sourced file and `exit 1` a file run directly. Under run.sh, which sources the file in the anchor's subshell, `return 1` ends only the `.`; the anchor's `[ "$fails" = 0 ]` then fails, so no marker is written and the file counts as a FAIL. lib.sh sets `fails=0` before the file is sourced, and nothing after the guard sets it back. Sourced from an interactive shell, it returns and leaves that shell open, as orca-85 decided for install-config-dir.test.sh's guard. Header comments stay above it.
- Under run.sh it always holds (see lib.sh step 4).
- It replaces the two guards before it: install-keep.test.sh's (`:4-7`) and install-config-dir.test.sh's (`:1-2`).
- Case 7 fails any `*.test.sh` without it.
- `tests/install-lib.sh` carries the same line under its header comment. Run directly it had no stop: `temp_dir` was undefined, `$_p` empty, and the `links_ok` probe wrote `/f` and `/l` (as root, in the container). Every file that sources it does so after lib.sh with HOME still `$ORCA_TEST_TMP/home`, so there the line holds. Were it to fail there, its `return 1` would end only install-lib.sh's `.`, and `fails=1` would still fail the file that sourced it. Case 7 checks only `*.test.sh` files, so it neither requires the line there nor flags it.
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
5. The wraps and stubs in `$d/bin`. Each wrap, and copy mode's `ln`, comes from the stub writer below.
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
- `rm -rf "$nf"` in handoff.test.sh (:61 and :101), a dir from `temp_dir`.

Each deletes a fixture inside a dir the harness built and checked, and none names a HOME whole. Case 7's HOME rule, while it stays, keeps it that way; that deletes go through `safe_rm` is an authors' rule (see "README").

## The fork bomb

How it happened:

- `cmd_test_affected` in `bin/orca-lc` passed every path `codegraph affected` prints to `testCommand`.
- codegraph counts `tests/lib.sh` and `tests/run.sh` as affected test files.
- Orca's `testCommand` is `bash tests/run.sh`, which sources each file it is given.
- Given `run.sh` itself, run.sh recursed about 8,300 levels on this branch. A failed fork also left `$(mktemp -d)` empty.

The fix: **`tests/run.sh` skips a file that is not a test.** It checks every named file first, before `bash -n` and before sourcing, in this order:

1. A file that does not exist gets its `== <name>` line and a counted `  FAIL: no such file: <name>`, as on base.
2. A file whose real path `realpath` cannot give, because `realpath` is missing or fails, gets its `== <name>` line and a counted `  FAIL: realpath failed`, whatever its name. So a run without a working `realpath` fails instead of skipping every file.
3. A file whose name, or the name of its real path (`realpath`), does not end in `.test.sh` is skipped: `SKIP: <file> is not a test file` on stdout, at column 0, where `<file>` is the path as given. It gets no `==` line, is not counted, and is never sourced. The realpath check catches an `x.test.sh` link to `run.sh`.

The summary reads `N/M test files passed`, followed by `, K skipped` when K is above 0. run.sh exits 0 when no counted file failed and at least one file was given, counted or skipped. So a run whose every named file was skipped passes (`0/0 test files passed, 1 skipped`), a run where `realpath` fails for every file fails, and a bare `tests/run.sh` that finds no test file still fails: the default glob `"$here"/*.test.sh` stays literal, and the literal name gets `FAIL: no such file`. The default glob always meets the name check.

The `orca-lc` on PATH is the installed stable copy, not this branch's `bin/orca-lc`, so this skip is the fix that protects this branch. Filtering in `orca-lc test-affected` itself (`testFiles`) is #301's; `bin/orca-lc`, `orca.example.json`, `README.md`'s config table and `docs/daily-use.md` stay as on base.

## Regression tests (`tests/temp-safety.test.sh`)

### Containment

These rules keep a regression from ever reaching the real `rm` or a path outside the test's own TMPDIR:

- Every fixture and stub lives under the test's own `$TMPDIR`. Each fixture runs through a nested `"$ORCA_SRC/tests/run.sh"`, so a `stop_file` kill ends only that fixture's group.
- Every nested run.sh starts with `$k/rmonly` first on PATH. It holds a recording `rm` that appends its arguments to the log and deletes nothing. Even run.sh's own cleanup of its root never reaches the real `rm`; the outer runner removes the leftovers with the test's TMPDIR.
- After sourcing `lib.sh` and `install-lib.sh`, each fixture body sets `PATH` to `$k/stubs` alone, unless its case says otherwise. That directory holds:
  - recording `rm`, `mkdir`, `git`, `cp`, `ln`, `chmod` and `mv`;
  - the case's own stubs, such as its `mktemp`, or a `sleep` that hands on to the real one.

  The recording stubs are `/bin/sh` scripts that use only builtins and have the log path baked in. A stub that hands on to a real tool comes from the stub writer, written from the test's own PATH, which never holds `$k/stubs`. A body that needs a real tool puts the real PATH back behind `$k/rmonly`, so the recording `rm` stays first.
- The fixture redefines `wrap`, `wrap_at` and `stub` so they only record. The real ones write `$d/bin/<tool>` through a shell redirect that no PATH stub can intercept; with an empty `$d` that is `/bin/<tool>`.
- The sandbox cases run in link mode. Copy mode calls `wrap_at` for `$d/bin/ln` directly, through the same kind of redirect; the redefinition records that call too. The fixture sets `links_ok=1` so link mode also runs where symlinks are missing.
- There is no root skip. Under these rules a regression running as root still reaches only stubs.
- A nested run.sh that might leave a process behind writes its output to a file or a fifo, never a `$(...)`, so a stray fixture cannot hold the test open. Only case 6 waits with a bound and KILLs run.sh's group on overrun; those waits are #352's and stay as they are. Cases 14-18 and 20-25 wait on run.sh, on a fifo or on EOF, never on a bound, and each ends under its own mutations in task 12.9. One mutation of the anchor would leave case 16 with no end: the test's stdin left on the pipe in place of `/dev/null`. It is not one of 12.9's (Risks, "Protections no case can fail"). Case 19's stand-in refuses a second entry, so a loop under its mutation ends in a FAIL.
- **Recorded pids.** Case 6 records the fixture's shell pid and its background child's pid. A recorded pid still alive once run.sh has exited fails the case. Nothing is signalled through a recorded pid: a leftover `sleep 47` ends on its own.
- A test gets no fd above 2 from the harness: the anchor's fds 3 and 4 are closed for it. The cases use fds 6-9 for their fifos, and a nested run.sh and its files inherit them.

### Cases

**Cases 1 to 4: `sandbox` refuses a bad temp dir.** Each fixture runs `one t_mark link`, where `t_mark` writes a marker:

1. `TMPDIR=$TMPDIR/gone`. The `mktemp` stub hands on to the real `mktemp` through the stub writer, so it fails as it did in the incident.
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
2. The test starts the nested run.sh in the background under `set -m`. Without job control a background job starts with INT ignored, and bash cannot trap a signal ignored on entry; `run_gate` has the same note. `set -m` can only keep INT at its default if the test itself has it there. On bash 3.2 that holds because the anchor runs the test as a pipeline element: under a background-and-wait anchor, the test started with INT ignored on 3.2, the nested run.sh inherited the ignore, and the INT round got exit 0 instead of 130 (proposal review, should fix 1). Under the pipeline anchor the round gets 130 on 5.3 and 3.2 (scratch).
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

**Case 15: the stop comes before the delete.** A probe `rm` first on the nested run.sh's PATH records its arguments, deletes nothing, and asks whether a fixture process is still alive. The case runs twice: once with TERM and once with USR1, a signal outside TERM, HUP and INT.

- Each run makes its own fifos, `p1`, `P2` and `out`, under its own `$k`, so a `ping` or `bye` left in a fifo by one run never reaches the next run's child.
- The test opens them as `exec 9<>p1; exec 7<>P2; exec 8<P2; exec 7>&-`. A plain `exec 8<P2` blocks until something opens `P2` for writing, which nothing would. Fd 7 holds a write end only for the open and is closed at once, so the test holds `P2`'s read end on fd 8 and no write end.
- The fixture's child opens `P2` for writing, prints `ready`, and sends its output to `/dev/null`. It then reads lines from fd 9: `ping` gets `alive` on `P2`, and any other line ends it.
- The probe `rm` checks it holds fds 8 and 9, sends `ping` on fd 9, and reads fd 8. A live child answers `alive`, and the probe prints `LIVE`. A dead one has closed `P2`'s only writer, so the read ends at once on EOF, and the probe prints `none`. It prints each line, with the arguments it was called with, on its stdout, which is run.sh's: into `out` here, into the output file in cases 16 and 18. It never prints on stderr, so no case's `LIVE` or `none` line rests on where the handler's stderr goes; case 21 checks that.
- run.sh's stdout and stderr go to the fifo `out`, which the test reads until `ready` or EOF. EOF means everything died before the fixture was ready: the case fails with `fixture never ready` and sends nothing. So nothing waits on a timer and nothing can hang.
- Once `ready` is read, the test sends the signal to run.sh's pid alone (`kill -<signal> %%` on a job started without `set -m`) and waits for it. It then sends `bye` on fd 9, reads the rest of `out`, and closes fds 8 and 9. It holds `out` open until run.sh has exited, so run.sh never gets a PIPE.

Each run asserts exit 128+signal (143 for TERM, and 128 plus `kill -l USR1` for USR1, 138 on Linux), the probe's `none` line for the root's `rm`, and no `LIVE` line. The `none` line is what the USR1 run checks: a run.sh that traps only TERM, HUP and INT still exits 138, because USR1's default ends it, but it never reaches the root's delete, so no `none` line is printed. Its file then runs on until the test's `bye` ends the child.

The probe is a fifo ping, not `kill -0`. A KILLed process still answers `kill -0` until it is reaped, and the leftover is reaped by init, not by run.sh: in scratch a `kill -0` probe saw a dead child as alive in 4 of 40 runs on bash 3.2. Only live code answers `alive`, and a process's fds are closed when it dies, before it is reaped, so the fifo probe does not race the reap.

**Case 16: the anchor KILLs what the file left.** The fixture leaves the same kind of child, started through `read -r _ < <(child)` so the file waits for `ready` before it ends and passes. The nested run.sh runs in the foreground with its output in a file; the probe `rm` runs at the file's own `safe_rm`. It asserts exit 0, `1/1 test files passed`, no `LIVE` line and no `Killed` or `Terminated` line. The test sends `bye` on fd 9 after run.sh has exited. The file's own end has two KILLs: the watcher's PIPE trap and the anchor's last `kill -KILL 0`. Without both, the child is still there at the delete and answers `LIVE`, then the `bye` ends it, so this pair mutation ends too. Either KILL alone still ends the child (Risks). Not every mutation of the anchor ends: with the test's stdin left on the pipe, the child holds the pipe's read end and the file never ends (Risks, "Protections no case can fail"). Each run of cases 16 and 18 makes fresh fifos and opens them as case 15 does, and the test closes fds 8 and 9 after it.

**Case 17: TERM ignored on entry.** `( trap '' TERM; exec run.sh f.test.sh )`. It asserts exit 1, `TERM is ignored on entry`, no `==` line, no `rm` in the log, and no marker.

**Case 18: a signal to the file's group from inside it.** The fixture leaves a child as in case 16, but one that runs `trap '' TERM` first, so TERM alone cannot end it. The file then runs `kill -TERM -- -$$`, which reaches every process in its group, and writes a marker after it. The nested run.sh runs in the foreground with its output in a file; the probe `rm` runs at the file's own `safe_rm`. It asserts exit 1, the file's FAIL line, `0/1 test files passed`, no marker and no `LIVE` line. Without a `kill -KILL 0` trap in the anchor or in its watcher, the anchor dies of the TERM before its last KILL, so the child is alive at the delete and answers `LIVE`; the test's `bye` then ends it.

The children in cases 16 and 18 are shell functions, `child() { …; }`, started as `read -r _ < <(child)`. bash 3.2 cannot parse a `case` pattern without its opening `(` inside `<(…)` or `$(…)`: it stops with `syntax error near unexpected token ';;'`. A function, or the pattern written `(ping)`, parses on 3.2 (scratch). Case 15's `( … ) &` parses either way.

**Case 19: a wrap that a shim runs again moves on.** It runs at the test's top level, outside any fixture and any nested run.sh, with its own kit:

- `$k/standin/rm` stands in for a guard that runs the first `rm` on its own PATH. It refuses a second entry: with its own marker already set, it prints `standin: entered twice` and exits 97. Otherwise it sets the marker, logs `standin`, and execs the first `rm` on PATH that is not itself.
- `$k/rec'rm/rm` is the recording `rm`. Its directory's name holds a `'`, so shape 1's stub carries a path with a `'` in it.
- `$k/tools/chmod` hands on to the real `chmod`. The stub writer writes it first, from the test's own PATH, so the writer finds a `chmod` on each shape's PATH.
- The stub under test is written with `( PATH=<shape>; wrap_at "$k/sb/rm" rm )` and run as `PATH="$k/sb" rm -f "$k/x"`, the way install.sh runs a wrapped tool.

The shapes:

1. PATH `$k/standin:$k/rec'rm:$k/tools`: exit 0, and the log holds `standin`, then the recording `rm`'s arguments.
2. PATH `$k/standin:$k/tools`: exit 126, `wrap: rm: each rm on the caller's PATH ran the sandbox's rm again`, and the log holds `standin` alone.
3. PATH `$k/tools`: exit 127 and `wrap: rm: not on the caller's PATH`.
4. PATH `$k/tools`, with the name `a-b`: `( PATH=$k/tools; wrap_at "$k/sb/a-b" a-b )` returns 1 and prints `wrap: a-b: not a shell name`, and there is no `$k/sb/a-b`.

Under the old `wrap`, one baked-in `command -v` path, shapes 1 and 2 reach the stand-in twice and fail with exit 97 and `standin: entered twice`. The stand-in's refusal is what makes that a FAIL and not a hang; the case uses no timer.

**Case 20: a watcher gone before `ready` runs no test.** The fixture writes a marker. The nested run.sh runs in a subshell that exports a function named `trap`, which wraps the builtin. Called in a subshell with `kill -KILL 0` as its action, it first KILLs its own shell (`sh -c 'kill -KILL $PPID'`), then calls `builtin trap`. Only the watcher sets that trap in a subshell: the anchor sets it at its top level, and run.sh's traps run `on_signal`. So the watcher dies at its first trap, before `ready`. The case asserts:

- the message `run.sh: <file>: its watcher ended before the test started; not run`;
- no marker;
- `0/1 test files passed`;
- exit 1.

On a test side that does not wait for `ready`, or on an anchor without the handshake, the fixture runs, the marker is written and the file passes. The case ends either way.

**Case 21: a refused root delete on a signal is reported.** It is case 15's TERM run, fifos, child and probe included, with one change: before it starts its child, the fixture writes another token into `$ORCA_TEST_ROOT/.orca-test-dir`, the nested run.sh's root marker. The handler's root delete is then refused. The case asserts exit 1, `safe_rm: refused <root>: its .orca-test-dir holds another token` and `run.sh: kept <root>` in `out`, and no probe line for the root. Those two lines are what the handler's stderr carries: under `{ wait %%; } 2>/dev/null` neither reaches `out`, and the exit is still 1.

**Case 22: a repeated signal runs the handler once.** It is case 15's TERM run with one change to the probe `rm`: at its call for the root, the delete inside the handler, it also sends `kill -HUP $PPID` once. `$PPID` is run.sh's pid there, since `safe_rm` is a function of run.sh's own, and a file `$k/sent` marks that the HUP was sent. The case asserts exit 143, exactly one probe line for the root, `none`, and no `LIVE` line. A handler that does not ignore its signals first runs again for the HUP: it deletes the root a second time, so the probe prints a second line for the root, and run.sh exits 129. Nothing waits: the HUP is sent from inside the root's delete, which only the handler runs.

**Case 23: a test cannot move the anchor's marker.** Two fixtures run through one nested run.sh each, in the foreground with their output in a file:

1. The fixture runs `set -- x x "$TMPDIR/none/ok" x` at its top level, with no `$TMPDIR/none`, and asserts nothing. The case asserts exit 0 and `1/1 test files passed`. An anchor that wrote `"$3"` after sourcing would try `$TMPDIR/none/ok`, fail, and count the file as a FAIL.
2. The fixture runs `_anchor_ok=$k/elsewhere`, a path under the test's TMPDIR, at its top level, and asserts nothing. The assignment fails and ends the test's subshell, so no marker is written. The case asserts `readonly variable` in the output, the file's FAIL line, `0/1 test files passed`, exit 1, and no `$k/elsewhere`. With plain names in place of readonly ones, the assignment holds, the anchor writes `$k/elsewhere`, and the case sees that file.

**Case 24: a signal at a file's own delete still deletes the root.** The fixture passes and leaves no process behind. The nested run.sh runs in the foreground with its output in a file, and a probe `rm` first on its PATH. The probe prints its arguments on stdout and deletes nothing. At its call for the file's dir, `$ORCA_TEST_ROOT/1`, it also sends `kill -TERM $PPID` once, as case 22's probe sends HUP, and a file `$k/sent` marks that the TERM was sent. The handler then runs inside the `safe_rm` that made that call. The case asserts exit 143, a probe line for `<root>/1`, exactly one probe line for `<root>`, and no `refused` or `kept` line. A `safe_rm` whose `base` hides run.sh's refuses the root as `is not strictly under <root>`: exit 1, both lines, and no probe line for the root. Nothing waits: the TERM is sent from inside the file's own delete, after the anchor has gone.

**Case 25: the anchor runs no file in a group it does not lead.** The case copies run.sh without its `set -m` and `set +m` lines into `$k/tests`, beside copies of lib.sh and safe-rm.sh, so the copy's lib.sh finds its own safe-rm.sh. The copy starts the anchor in the copy's own group, so without the check the anchor's `kill -KILL 0` KILLs the copy itself, and, were the copy not under `setsid`, its caller's group too. The fixture writes a marker. The copy runs under `setsid -w`, with the recording `rm` first on its PATH, so the only group such a KILL could reach is the copy's own, which nothing else is in. The case asserts `run.sh: <file> got no process group of its own; not run` in the output, no marker, and exit 1: a KILLed copy exits 137, or 9 through a `setsid` that forked. `setsid` is util-linux; where it is absent, as on macOS, the case prints `  note: no setsid; case 25 not run` and runs nothing, as gate.test.sh's `setsid` blocks are skipped there.

### Running the cases before their fixes

Each case is written before its fix and seen failing, then passing after it:

- Cases 1–7 came right after the move and before any fix, run through `orca-lc test-affected`. That run reproduced the empty-`$d` path, which is safe only because of the containment rules above.
- Case 8 came before run.sh's refusal. Until that refusal landed, test-affected fork-bombed this branch, so the gate (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`) ran it.
- Case 7's widening and cases 9–12 came before their fixes, run through test-affected.

The cases Excalimbito's review, the proposal reviews and the user's 2026-12-15 calls change or add (tasks 12.0 and 12.2) fail first like this:

- case 8 on the counted `FAIL: not a test file`;
- case 11 on the old `CLAUDE_CONFIG_DIR` check;
- case 14 on Excalimbito's mutation, the mktemp checks replaced by `rr=$root`: shapes 1 and 2 fail on the message (`cannot mark`), shape 3 runs the file;
- case 15, both runs, on the other mutation, `safe_rm` moved before the stop in the handler: the probe answers `LIVE`;
- case 15's USR1 run on run.sh trapping only TERM, HUP and INT: exit 138 with no `none` line for the root;
- case 16 against the anchor without its last `kill -KILL 0` and with no PIPE trap in its watcher: `LIVE`;
- case 17 before the refusal;
- case 18 against the anchor with no `kill -KILL 0` trap in the anchor or in its watcher: `LIVE`;
- case 19 on the old one-line `wrap` written at case 19's own call, in place of its `wrap_at "$k/sb/rm" rm`: shapes 1 and 2 exit 97 with `standin: entered twice`;
- case 19 on a writer in lib.sh that keeps only its first candidate: shape 1 exits 126 in place of 0, which shows the case runs lib.sh's writer;
- case 19's shape 4 on a writer without its name check: it returns 0 and writes `$k/sb/a-b`; and its shape 1 on a writer that writes a candidate without escaping its `'`: the stub cannot parse and exits 2;
- case 20 on a test side without its `read -r _`: the marker is written and the file passes. Case 20 also fails on the run.sh it is written against, which has no anchor yet;
- case 21 on the run.sh it is written against, whose handler runs inside `{ wait "$pid"; } 2>/dev/null`: exit 1 with neither line in `out`. Its mutation is run.sh's `wait %% 2>/dev/null` put back as `{ wait %%; } 2>/dev/null`, with the same result;
- case 22 on a handler without its first step: exit 129 and two probe lines for the root. The run.sh it is written against ignores HUP in its handler, so case 22 passes there;
- case 23 on the run.sh it is written against, which writes `"$3"` after sourcing and binds no readonly name: both fixtures fail it. Its mutations are an anchor that writes `: > "$3"` after sourcing, which fails fixture 1, and an anchor whose first line binds plain names, which fails fixture 2;
- case 24 on the run.sh it is written against, whose EXIT trap runs `safe_rm "$root" "$base"` inside the file's own `safe_rm` once the handler exits: exit 1 with `safe_rm: refused <root>: is not strictly under <root>` and `run.sh: kept <root>` (the fourth proposal review, on its copy of that run.sh). Its mutation is `safe_rm`'s `_safe_rm_base` named `base` again, with the same result;
- case 25 on an anchor without its leader check: the copy's anchor runs the file, which writes the marker, and its last `kill -KILL 0` KILLs the copy's group, so there is no refusal line and the exit is not 1. Its mutation removes the check's line from run.sh, which case 25's copy carries.

The old `wrap` goes into case 19's own call, never into lib.sh. In lib.sh it would write install.test.sh's wraps too, and the mutation run reaches install.test.sh: on a host whose PATH has an `rm` guard, its copy cases would loop as apply's run did. The first-candidate writer is safe in lib.sh: there install.test.sh's `rm` ends in the 126 line, not a loop. Case 19 has no red run on the tree before task 12.0: until the writer is in, any run that reaches install.test.sh can loop. Its red runs are the two mutations above and the scratch runs.

Cases 15, 16 and 18 were run in scratch, on bash 5.3 and 3.2, against a toy runner of this shape with a pipeline anchor without the handshake and fresh fifos for each run. With the fix: 30 runs of each case and of each of case 15's signals, all `none`, and case 18 never wrote its marker. Each mutation: 5 runs on each version, all failing as listed. Cases 16 and 18's shapes then ran again against the handshake anchor, on each version. With the fix, the child was gone at the anchor's end in 5 of 5 and 10 of 10 runs, and case 18 never wrote its marker. Case 16's pair mutation left the child alive in 5 of 5 runs, and case 18's in 10 of 10. Neither of the anchor's two traps alone, nor either of the file's two end-of-file KILLs alone, makes a mutation a case can see; Risks says why.

Cases 19 and 20 ran in scratch on bash 5.3.9 and 3.2.57, with the same results on each. Case 19 gave its three shapes under a prototype writer, 97 in shapes 1 and 2 under the old `wrap`, and 126 in shape 1 under the first-candidate writer. Case 20 gave the message and no marker under the handshake anchor, and the marker under a test side without its `read` and under a pipeline without the handshake.

The shapes of cases 21-23 and of case 19's new shape and dir ran in scratch on bash 5.3.9 and 3.2.57, with the same results on each (the third proposal review and propose). A handler that refuses the root delete printed both lines under `wait %% 2>/dev/null`, and nothing under `{ wait %%; } 2>/dev/null` or the shape of the run.sh the cases are written against. A probe that sends HUP once at the root delete gave exit 143 and one root line with the ignore, and 129 and two lines without it. A top-level `set --` left the readonly anchor's marker in place and made a `"$3"` anchor's write fail. An assignment to `_anchor_ok` stopped the test with `readonly variable`, and with plain names it wrote the marker where the test pointed. A stub whose candidate path holds a `'` ran its candidate when written with `'\''`, and exited 2 on a syntax error when written raw.

Case 24's shape ran in scratch on bash 5.3.9 and 3.2.57 (propose, after the fourth proposal review), against a toy of the design's run.sh with a probe that sends TERM at the file's own delete. With `safe_rm`'s locals prefixed, 30 of 30 runs on each version exited 143 with one probe line for the root and no `refused` line. With them plain, 30 of 30 exited 1 with the refusal and `kept`, and no probe line for the root.

## README

The paragraph in Contributing, right after "Run the tests with `bash tests/run.sh`…", says:

- the suite never deletes a `HOME`: a case that needs a fresh one gets a new empty dir in its sandbox, and the old one goes when the sandbox does;
- every directory the harness deletes goes through `safe_rm` (`tests/safe-rm.sh`), an authors' rule. It resolves symlinks and refuses:
  - `/`;
  - the real `HOME` and every directory above it;
  - anything outside the run's temp root;
  - any directory without the run's `.orca-test-dir` marker;
- each test file gets its own temp root with `HOME` inside it, and `temp_dir` stops the file unless `mktemp -d` gave a directory under that root;
- any of HUP, INT, QUIT, ILL, TRAP, ABRT, BUS, FPE, USR1, SEGV, USR2, PIPE, ALRM, TERM, XCPU, XFSZ, VTALRM, PROF or SYS to `tests/run.sh`, and the end of each file, leaves no process in the file's own process group; a process that starts its own group or session is not covered (#354), nor is a file whose anchor alone gets a KILL, or a signal it does not trap, from outside (Risks);
- `tests/run.sh` skips a file that is not a `*.test.sh`;
- what the tree check (temp-safety case 7) checks: temp dirs come only from `temp_dir`, and every test file starts with the guard line;
- run the suite only through `tests/run.sh`, `orca-lc test-affected` or `orca-lc gate`, and never set `TMPDIR`, `ORCA_TEST_TMP` or any other `ORCA_TEST_*` by hand.

## Overlaps

- **PR #342 (ORCA-340):**
  - adds a parallel runner to `tests/run.sh` (`ORCA_TEST_JOBS`) and `run_case` to `lib.sh`;
  - rewrites `one()` into `one_body` plus `run_case`;
  - adds `tests/run.test.sh`.

  It rebases onto the move to `install-lib.sh`, onto the stub writer, onto run.sh's `safe_rm`, marker and token, and onto the anchor. It must keep one anchored process group per file and the KILL before cleanup. `run_case`, and any per-job dir it makes, deletes only through `safe_rm`, with the job dir marked.
- **PR #296:**
  - adds a per-file timeout to `tests/run.sh`, using `set -m` and `</dev/null`;
  - traps INT and TERM but not HUP;
  - adds `tests/run.test.sh`.

  A timeout kill is exactly what triggers this bug. Its rebase keeps the anchor, the signal list and the KILL before cleanup; its timeout, if the user's timer rule leaves it one, stops a file with `kill -KILL %%` and `wait %%`.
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

- Risks records that gate.test.sh's `signal_gate` on main keeps the old pattern, and #351 follows it up; #347 does not touch that file — user (PR #350 local review round 2, 2026-12-14). Propose's reading, pending the user's confirmation: "that file" means `signal_gate`, since #347 changes gate.test.sh at :28 and with the guard line (see "2026-12-15: the proposal review").
- design.md states what a stop leaves. A file's own end keeps its pass or fail result. A run a signal interrupts exits 128+signal — user (PR #350 local review round 2, 2026-12-14).
- Three text fixes ride along:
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
- The TERM refusal probes with a child bash that sends itself TERM, since bash 3.2's `trap -p` prints nothing for a signal ignored on entry. The probe's output is captured and compared, so run.sh prints no `Terminated` line — propose, following should fix 1 and the proposal review's suggestion E.
- Each signal name is trapped on its own after `kill -l` knows it, so a name one platform lacks sets no trap and prints nothing — propose, following should fix 3.
- The anchor refuses to run a file unless `kill -0 -- -$$` finds its own group, and the file counts as a FAIL — propose, following blocker 1.
- run.sh's checks run in this order: a missing file is a counted FAIL, then a non-test name is skipped. The summary adds `, K skipped` when K is above 0 — propose, following suggestion `testFiles`.
- The guard line is each file's first line that is neither blank nor a comment, so header comments stay first — propose, following should fix 2.
- Only `CLAUDE_CONFIG_DIR` may name a dir that does not exist yet, since install.test.sh :154, :163, :392 and :474 need it; HOME must exist — propose, following should fix 6.
- Case 11's `CLAUDE_CONFIG_DIR` rows are `$d/x/../..`, `$d/y/../..` without `y`, the symlink out, the fake real HOME and a missing `$d/cfg` — propose, following should fix 6.
- The new tests are cases 14-18; the fixture's readiness reaches the test through a fifo read until `ready` or EOF, never a bound, and case 13's number is not reused — propose, following should fix 7, the timer rule and the proposal review's should fix 3.
- Case 14 has no empty-output shape: under `rr=$root` it would write `/.orca-test-dir` as root — propose, following should fix 7.
- The mutation list for case 7's dropped rules is tasks 12.10 — propose, following suggestion case 7.
- The changed requirements are written in proposal.md's `## Requirements`, because the change has `skip_specs: true` — propose, following the handoff.
- Decision lines that a later decision replaced are removed, not marked — propose, following the handoff ("do not add history").

### 2026-12-15: the proposal review

The proposal review of the same day raised four should-fix points and three suggestions on this design. Propose settled each one below; the line on `signal_gate` waits for the user's confirmation.

- The anchor runs the test as one element of a foreground pipeline, with a watcher as the other that traps each listed signal with `kill -KILL 0`. The test never runs in the background, so it keeps INT and QUIT at their default on bash 3.2, and no `trap - INT QUIT` is needed — propose, following the proposal review's should fix 1 and the timer rule.
- Both of run.sh's waits are `wait %%`, never a bare `wait`, so a job bash reaped before the wait leaves the job table. The window that is left, from bash's reap of the anchor to its next `wait %%` or `kill -KILL %%`, is recorded in Risks and not closed: no check without a timer closes it — propose, following the proposal review's should fix 4.
- The 2026-12-14 line on `signal_gate` is about that function, not the whole file. #347 changes gate.test.sh at two places only: :28 makes `HERDR_STUB` with `temp_dir`, and the guard line goes in as in every test file. `signal_gate` (:57-66), with its signals through a saved pid at :62-65, stays as it is for #351. The 2026-12-14 line keeps the user's words, with this reading marked on it as pending the user's confirmation — propose, following the proposal review's should fix 2 and the second proposal review's suggestion 3.
- Case 15 runs a second time with USR1, and new case 18 sends TERM to the file's group from inside it. 12.9 shows each failing on its mutation: run.sh trapping only TERM, HUP and INT, and the anchor with no trap in either of its two shells — propose, following the proposal review's should fix 3.
- Cases 15, 16 and 18 make fresh fifos for each run, open them as `exec 9<>p1; exec 7<>P2; exec 8<P2; exec 7>&-`, and end their child with a `bye` on fd 9 after run.sh has exited — propose, following the proposal review's suggestion D.
- `stop_file`'s KILL, the leader check and each of the anchor's two traps alone have no check that fails without them; Risks records them as defence in depth. 12.10's root-delete mutation is two mutations, one for each of run.sh's root deletes — propose, following the proposal review's suggestion F.

### 2026-12-15: the second proposal review

The second proposal review approved the design with five suggestions. Propose took each one.

- The watcher's trap is named as what makes INT's KILL immediate; every other listed signal is KILLed at once without it — propose, following the second proposal review's suggestion 1.
- INT and QUIT are at their default for the test only when run.sh has them there; the anchor's text, the pipeline's and the scenario say so — propose, following suggestion 2.
- The anchor binds its arguments to readonly `_anchor_*` names as its first line, so the marker path it reads after the test is sourced cannot be changed by the test — propose, following suggestion 5.
- Suggestions 3 and 4 are text fixes to the 2026-12-14 round-2 lines above — propose.

### 2026-12-15: the user's calls

Propose put three points to the user through the orchestrator: how to close the INT before the watcher's traps, the rm-guard loop that apply's first run of task 12.1 found, and where the fix for that loop lives. The user took option (a) on each.

- The anchor's handshake runs on its pipeline's own pipe. The watcher, on the left, sets its traps, writes `ready`, then fills the pipe with a builtin write loop and ends in `kill -KILL 0`. The test side, on the right, reads `ready` before it starts the test; on EOF it prints `run.sh: <file>: its watcher ended before the test started; not run` and exits 1, so the file FAILs. At the file's end the test side's exit makes the watcher's write fail, and its PIPE trap KILLs the group. This closes the INT before the watcher's traps; the watcher KILLed alone after `ready` is in Risks — user (2026-12-15, call 1 (a): B on the pipeline's own pipe).
- A stub that hands a call on to a real tool walks the caller's PATH at write time and hands on to the next candidate each time it is run again, through a marker exported per tool name. With no candidate left it exits 126, and with none at all 127. Its two gaps, a shim that clears the environment and a same-name child of the real tool, are in Risks. This answers the rm-guard loop of apply's first run, in install.test.sh's `t_twice (copy)` — user (2026-12-15, call 2 (a): the hand-off).
- One shared writer in lib.sh writes that stub at all seven sites that baked a `command -v` path: `wrap`, copy mode's `ln`, install.test.sh's `t_shasum`, `t_symlink_nof` and `t_crlf_jq`, and temp-safety.test.sh's `mktemp` and `sleep` stubs (:10) and its `cat` stub (:327) — user (2026-12-15, call 3 (a)).
- The writer, its seven sites, the fixture's redefinition and case 19 are one task, 12.0, done before any run. Until the writer is in, a run that reaches install.test.sh loops on a host with an `rm` guard; 12.1's run moves after 12.0 — propose, following call 2 and apply's first run.
- The fixture redefines `wrap_at` to record, as it does `wrap` and `stub`, since copy mode calls the writer directly — propose, following call 3 and Q3.
- Case 19 shows the hand-off with a stand-in guard that refuses a second entry, so the old `wrap` ends in a FAIL, never a hang. The old `wrap` mutation goes into case 19's own call, since in lib.sh it would loop install.test.sh; a first-candidate writer in lib.sh shows that case 19 runs lib.sh's writer — propose, following call 2 and the timer rule.
- Case 20 KILLs the watcher before `ready` through an exported `trap` function, and fails on a test side that does not wait for `ready` — propose, following call 1 and the timer rule.
- Case 16's mutation is the anchor without its last KILL and the watcher without its PIPE trap. Each alone still KILLs at the file's end, so Risks lists them as protections no case can fail — propose, following call 1.
- The `command -v` stubs outside the seven sites (base.test.sh:108, leak-check.test.sh:266, role-sessions.test.sh:206, :212 and :257) stay as they are; they go to the orchestrator as a possible follow-up — propose, following call 3.

### 2026-12-15: the third proposal review

The third proposal review raised three should-fix points and four suggestions. Propose fixed each should-fix point and took all four suggestions; none changes a user decision.

- Both of run.sh's waits are the simple command `wait %% 2>/dev/null`, not `{ wait %%; } 2>/dev/null`. A trap handler inherits a compound command's redirections, so the group form sent the handler's `safe_rm: refused` and `run.sh: kept` lines to `/dev/null`. New case 21 shows them reaching run.sh's stderr, and case 15's probe prints on stdout only — propose, following the third proposal review's should fix A.
- The test's `</dev/null` joins Risks' "Protections no case can fail": under its mutation case 16 never ends. The containment rules and case 16's text say which mutation ends and which does not — propose, following should fix B.
- New case 22 shows the handler ignoring a repeated signal, and new case 23 the anchor's readonly names, each with its 12.9 mutations. Neither mechanism stays without a case — propose, following should fix C.
- The stub writer refuses a tool name that is not a shell name, with `wrap: <name>: not a shell name` and status 1, and writes no stub. It does not map the name, so two tools never share a marker by accident. Case 19's shape 4 shows the refusal — propose, following suggestion S1.
- The writer writes each candidate with its `'` escaped as `'\''`, and case 19's recording `rm` sits in a dir whose name holds a `'` — propose, following suggestion S2.
- The PATH order in "The stub writer" is `$TMPDIR/bin`, then `$ORCA_SRC/bin`, and task 12.3 names its base as the merge-base with main, not a sha — propose, following suggestions S3 and S4.

### 2026-12-15: the fourth proposal review

The fourth proposal review raised one should-fix point and two suggestions. Propose fixed the should-fix point and took both suggestions; none changes a user decision.

- `safe_rm`'s locals carry a `_safe_rm_` prefix, as `resolve_dir`'s and `temp_dir`'s do, and no function run.sh calls makes `root` or `base` local. A signal at a file's own delete runs the handler inside `safe_rm`, where a plain `base` hid run.sh's and the root's delete was refused. The prefix is the fix, not a new name in the handler: it keeps every trap that runs inside `safe_rm` reading run.sh's names, `root` included. New case 24 sends TERM from the probe at the file's own delete, and 12.9 lists its mutation. The fault predates the change, through the current run.sh's EXIT trap; the change owns the fix because it rewrites the handler — propose, following the fourth proposal review's should fix D.
- A listed signal that reaches run.sh just as the anchor dies can print the anchor's `Killed` line on run.sh's stderr. design.md says so where the waits are described and in Risks. run.sh leaves the line: hiding it would take bash's own reports off run.sh's stderr for the whole loop — propose, following suggestion S5.
- No command run.sh can be inside when a signal lands carries a redirection on a compound command, not only its waits. `safe_rm` reads its marker's token with the simple command `read -r … 2>/dev/null <` — propose, following suggestion S6.

### 2026-12-15: the fifth proposal review

The fifth proposal review approved with four suggestions. Propose took all four as text and task changes; none changes a user decision.

- In run.sh and every function it calls, a redirection sits only on a builtin or an external command, never on a function call: bash keeps a function call's redirection in force for the whole body, and a handler run inside it inherits it. 12.4's text check covers redirected calls of run.sh's and safe-rm.sh's functions — propose, following the fifth proposal review's S7.
- The requirement no longer says the handler deletes the root wherever the signal lands. A group signal that cuts off the root's own delete at the normal end, after that delete removed the root's marker, leaves the root refused and kept, with exit 1. The requirement and Risks name the case, and the design leaves it as it is, since it fails safe — propose, following S8.
- design.md's opening no longer counts the proposal reviews — propose, following S9.
- `safe_rm`'s simple-form token read joins Risks' "Protections no case can fail". No case shows it without strace or a timer: an exported function in place of `read` carries its redirection into its body under either form — propose, following S10.

### 2026-12-15: PR #350 second review

- `wait %%` returns once the anchor is reaped, not once its group is empty, so an anchor ended alone from outside, by a KILL or a signal it does not trap, leaves its test running while its dir goes. Risks records it, and run.sh's comment, this design, proposal.md's Out of scope and README name the exception where they said nothing is ever deleted under a running file. It stays open: a group probe after `wait %%` finds a normal end's group still exiting, so a fix needs a poll and a kept pid, which the two walls rule out — orchestrator, PR #350 second review.
- The anchor's leader check gets case 25. It fires only when run.sh starts the anchor without `set -m`, so the case runs a copy of run.sh without those lines, under `setsid -w`: without the check, the anchor's `kill -KILL 0` reaches only the copy's own group. It leaves Risks' "Protections no case can fail" — orchestrator, PR #350 second review.
- The guard line sets `fails=1` before `return 1 2>/dev/null || exit 1`. Under run.sh a failed guard returned from the file's `.` with `fails` still 0, the marker was written and the file passed; now it fails the file. A source from an interactive shell still returns, as orca-85 decided — orchestrator, PR #350 second review.
- Case 6's nested run.sh joins the processes outside the group, in Risks and proposal.md's Out of scope: a stop during temp-safety.test.sh leaves it running in the deleted root. Its fix waits for #352, after this change merges, and case 6 stays as it is here — Excalimbito (PR #350 second review, 2026-12-15).
- The window in which bash 5.3.20 keeps the anchor's job after `wait %%` (Risks, "A job kept after `wait %%`") is accepted, as the reap-to-wait window is: no check without a timer closes it — orchestrator, PR #350 second review.

## Risks

- **`set -m` portability.** `run_gate` already relies on `set -m` and group kills on Linux, macOS bash 3.2 and Git Bash. bash ≥3.1 has `printf -v`. On bash 5.3 and 3.2 (scratch), `%%` is valid right after `&`, and `kill %%` after `wait %%` says `no such job`, as on 5.2.15. On 5.3.20 it says so only once bash has forked after the wait ("A job kept after `wait %%`", with the probe). Git Bash and macOS were not run.
- **stdin.** Test files now read stdin from `/dev/null`. Under `orca-lc gate` they already did; only a bare `tests/run.sh` at a terminal changes.
- **A process in uninterruptible sleep.** A KILL is pending until a member in D state finishes its syscall. `wait %%` returns when the anchor dies; the stuck member may outlive run.sh's delete of the file's dir for that one syscall.
- **A finished job not yet reported.** bash reaps a child in its SIGCHLD handler, at any moment, and the job stays in the job table until a `wait` names it or bash reports it. `kill %%` on that job sends to its stored group id, on bash 5.3 and 3.2 alike (scratch; strace on 5.3 shows the `kill` reaching the old id and getting `ESRCH`). After a bare `wait` the entry stays, which is why run.sh's waits are `wait %%`. Even so, a window is left:
  - at the start, from the reap to the `wait %%`, with only `set +m` between;
  - in the handler, when the signal interrupts `wait %%` just as the anchor dies, until `kill -KILL %%`.

  Reaching a stranger in that window takes every member of the group gone and its id handed out again to a new group leader, inside those few builtins. Linux hands pids out in order, so that means the pid counter wrapping round within the window. No check without a timer closes it: `jobs -r` before the kill is a check, then an act. Accepted (proposal review, should fix 4).
- **A job kept after `wait %%`.** On bash 5.3.20 the anchor's job stays in the job table after `wait %%` returns, until bash next forks. `bash -c 'set -m; ( sleep 3 & exec sleep 0.2 ) & set +m; wait %% 2>/dev/null; kill -0 %% 2>/dev/null; echo kill0=$?'` prints `kill0=0` on 5.3.20, and `kill0=1` with `/bin/true` between the wait and the `kill`; on 5.2.15 the same probe gives `no such job`. In run.sh this window runs from the `wait %%` for a file's anchor to the first `$(...)` in that file's `safe_rm`, in `resolve_dir`. A signal there runs the handler, whose `kill -KILL %%` goes to the dead anchor's stored group id. Reaching a stranger takes what the previous risk takes, the group empty and its id handed out again within those few builtins. Accepted, as that one is.

  The second window can also be seen on run.sh's stderr. bash may report the dead anchor, `<pid> Killed …`, before the handler's first command, outside every redirection run.sh holds, and the handler's own `wait %%` then returns 127. It showed in 4 of 400 runs on 5.3.9 and 3 of 400 on 3.2.57 (the fourth proposal review, S5). The line is cosmetic, and run.sh leaves it: hiding it would mean keeping bash's own reports off run.sh's stderr for the whole loop, for example by writing run.sh's lines on a saved fd.
- **INT and QUIT on bash 3.2.** bash 3.2 ignores INT and QUIT in a command it starts in the background without job control; `trap -` cannot undo that, and every process the command execs inherits it. So the anchor never starts the test in the background: as a pipeline element the test keeps both at their default on 3.2 and 5.3 (scratch), as long as run.sh has them there. A run.sh started with `&` by a script without job control hands both on ignored, and nothing in the anchor can undo that. A later change that moves the test into a background command brings the ignore back, and only a 3.2 run shows it: on 5.x, case 6's INT round passes either way. gate.test.sh's INT block (:73-84) keeps its own `env --default-signal=INT`; this change does not touch it.
- **A signal to the anchor's pid alone.** A listed signal sent to the anchor's pid, not to its group, is caught by the anchor's trap, which bash runs only after the pipeline returns. The KILL then waits until the test ends. Nothing sends one: run.sh sends only `kill -KILL %%`, and a signal to the group reaches the watcher too.
- **The watcher KILLed alone after `ready`.** A KILL sent to the watcher's pid alone, by something outside run.sh, once the test side has read `ready`, leaves the test running without the watcher. An INT the test catches is then KILLed only when the test ends, as under the previous risk. At the test's end no PIPE trap fires, and the anchor's last `kill -KILL 0` ends the group. The outcome is safe: run.sh waits for the anchor before any delete, so nothing is deleted under the running test; only the KILL is late. Nothing in the harness signals the watcher alone. Before `ready`, the same KILL makes the file a FAIL without running it (case 20).
- **A shim that clears the environment.** The stub writer's marker travels in the environment. A shim that clears it (`env -i`) before it runs the first program of the name on its PATH brings the stub back to its first candidate, which is that shim, and the loop is the one apply's run met. No such shim has been seen. The user took the hand-off with this gap (2026-12-15).
- **The marker reaches the real tool's children.** The real tool inherits the exported marker. A child of the same name that it runs by PATH gets the next candidate, or the 126 line when none is left, so it fails loudly where it would have run the same tool. None of the wrapped tools runs its own name by PATH; git runs its helpers from its exec-path. The user took the hand-off with this gap (2026-12-15).
- **The anchor KILLed alone.** A KILL sent to the anchor's pid alone by something outside run.sh, such as the OOM killer, or a signal the anchor does not trap, such as IO, PWR or STKFLT, ends it while the test runs on. `wait %%` returns once the anchor is reaped, not once its group is empty, so run.sh then deletes the file's dir under the running test and goes on to the next file beside it. `temp_dir` stops the file at its next temp step (the guard line runs once, when the file is sourced), and the watcher's PIPE trap KILLs the group when the test side ends. No check closes it within the two walls. A probe of the group right after `wait %%`, `kill -0 -- -<anchor pid>`, cannot tell it from a normal end: the members the anchor's own KILL reached are still exiting then. In scratch (5.3, a file leaving six children) the probe found the group in 500 of 500 normal ends, and it was gone about 100 µs later. Waiting for it to empty is a poll with a bound, and the probe keeps the anchor's pid. The container run `r2-merged`, line `X15`, shows it.
- **Protections no case can fail.** Some protections have no check that fails when they go:
  - `stop_file`'s KILL. With TERM in its place, cases 1–5 and 10 still pass: the TERM reaches the watcher, whose trap turns it into the group KILL. The KILL stays so that `stop_file` does not rest on the anchor's traps.
  - Each of the anchor's two traps alone. Case 18 fails only when both go:
    - With only the anchor's trap, the TERM ends the test side and the watcher, the pipeline returns, and the anchor's deferred trap KILLs the group before run.sh's delete, so case 18 passes (10 of 10 runs on each version with the handshake anchor). The watcher's trap matters only for INT, which the test side outlives when the test catches it: in scratch, such a test ran on to its end without the watcher's trap, and was KILLed at once with it. TERM, USR1, HUP and QUIT were KILLed at once either way (the second proposal review, 5.3 and 3.2).
    - With only the watcher's trap, the anchor dies of the signal while the watcher's KILL is on its way, and run.sh's delete races that KILL. Without the handshake the race showed on both versions: case 18 failed 1 run in 5 on 3.2 in propose's runs, and 1 in 10 on 5.3 in the second proposal review's. With the handshake anchor it did not show in 10 runs on each version.

    A case that showed either trap missing would have to wait on a timer, or would hang under its mutation, so neither is written.
  - The test's `</dev/null`. Without it, the test's stdin is the test side's, the pipe's read end. A process the test leaves then holds that read end after the test side exits, as case 16's `<(child)` child does, so the watcher's write never fails, it never gets PIPE, and the pipeline never returns: under that mutation case 16 does not end (the third proposal review, scratch). A case that ended under it would need a timer, so none is written. `/dev/null` also keeps the watcher's fill lines from a test that reads its stdin.
  - `safe_rm`'s token read as a simple command, and with it the rule that keeps a redirection off every function call and compound command run.sh can be inside, apart from the waits, which case 21 shows. Put back as `{ read -r …; } 2>/dev/null`, every case still passes: the handler loses its lines only when the signal lands inside the read of one small file. With TERM injected by strace at the open of a file's marker, the simple form printed both of the handler's lines in 3 of 3 runs and the group form none (the fifth proposal review, S10, 5.3). No case lands a signal there without strace or a timer. An exported function in place of `read`, as case 20 replaces `trap`, is itself a function call: it carries the redirection into its body under either form, and both forms lose the lines (scratch, 5.3). Only 12.4's one-time text check sees the group form.
  - The anchor's last `kill -KILL 0` and the watcher's PIPE trap, each alone. Each KILLs the group at the file's own end, so each covers the other: with either one gone, case 16's child was gone at the delete in 5 of 5 runs on each version. Case 16 fails only when both go, and that pair is its mutation. The anchor's last KILL stays for a watcher KILLed alone after `ready`; the PIPE trap is one of the watcher's listed-signal traps.
- **Processes outside the group.** The group KILL does not reach a process that left the group: a `setsid` (`gate.test.sh:60`), `orca-lc gate`'s own `set -m` group (`bin/orca-lc:159`), or temp-safety case 6's nested run.sh, started under `set -m` (`temp-safety.test.sh:110`). #354 owns the class. `run_gate`'s trap forwards a caught signal to its group, but run.sh's stop is a KILL, so that trap never runs and the gate's group runs on. Case 6's nested run.sh is the one a stop meets most: a stop of the outer run.sh while temp-safety.test.sh runs leaves it, its anchor and the fixture's `sleep 47` running in the deleted root for up to 47 s, and a write of theirs during the outer root's delete can fail it (`Directory not empty`), so run.sh keeps the root and exits 1 instead of 128+signal. Case 6's own fix is #352's, after this change merges.
- **A run.sh killed outside its list.** An unlisted signal or a KILL to run.sh keeps the root in TMPDIR. The anchor still KILLs its group when the test ends.
- **A signal during the root's own delete.** At the normal end run.sh deletes the root with the listed signals still trapped, and the root's `rm -rf` runs in run.sh's own process group. A signal sent to that group, such as Ctrl-C's INT, ends the `rm` and runs the handler. When the `rm` had already removed the root's marker, the handler's `safe_rm "$root" "$base"` refuses with `has no .orca-test-dir marker`, run.sh prints `run.sh: kept <root>` and exits 1, and what is left of the root stays in TMPDIR (the fifth proposal review, S8, scratch, 5.3 and 3.2).
  - The window runs from the marker's removal to the root's own `rmdir`. Before it the handler deletes the root; after it the root is gone and `safe_rm` returns 0.
  - A signal to run.sh's pid alone runs the handler only once the `rm` has ended, with the root gone.
  - The handler's own delete cannot meet it: its `rm` inherits the 19 ignored signals.

  It fails safe: nothing outside the root is touched, and the refusal is printed. Accepted.
- **Orphans after a group KILL.** The test's subshell and its children are reaped by init or a subreaper, not by run.sh. Case 6's "already gone when run.sh has exited" relies on that reaping being prompt; 600 scratch runs on bash 5.3 and 3.2 left no zombie.
- **Outside run.sh.** `stop_file` in an interactive shell that sourced lib.sh by hand, with `ORCA_TEST_*` set, KILLs that shell's group when the shell leads it.
- **Rebase cost.** #342 rebases onto the move, onto the stub writer at install-lib.sh and install.test.sh's three sites, and onto run.sh's process-group logic, and #296 onto the signal handling.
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
- **`signal_gate` on main.** Case 6's pattern came from `signal_gate` in gate.test.sh (:57-66). That function still signals through a saved pid (:62-65): it sends a TERM to the recorded pid it finds alive 3s after its signal (`kill "$(cat "$pf")"`), with no check that the pid is still the fixture's. On a host that hands pids out again quickly, it could reach a process outside its fixture. #347 does not touch `signal_gate`; follow-up issue #351. In gate.test.sh, #347 changes only :28, which makes `HERDR_STUB` with `temp_dir`, and adds the guard line.
- **The overrun KILL.** On overrun, case 6 KILLs run.sh's group right after a `kill -0` found run.sh alive. Bash reaps a finished background job on its own, so the KILL could reach a stranger's group only if run.sh ended between those two builtins and its group id were handed out again at once. #347 leaves it as it is; it is open in follow-up #352, which owns a better solution.
