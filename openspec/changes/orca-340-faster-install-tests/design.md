## Context

`tests/run.sh` runs each `tests/*.test.sh` as `bash -c '. lib.sh; cd "$TMPDIR"; . <file>; [ "$fails" = 0 ] && : > <marker>'`, giving file N its own `$root/N` as `TMPDIR` and removing it afterwards. In `tests/install.test.sh`, `one <case> <mode>` runs a case function in a subshell that builds its own sandbox (`mktemp -d` under `TMPDIR`, a `git clone` of `$ORCA_SRC` into `$d/src`, a stubbed `PATH`, `HOME=$d/home`) and exits with its failure count (capped at 99). `both` runs a case in copy mode and then in link mode. The `one`/`both` calls sit at the top level of the file, between the case definitions, so each case starts from the shell state at that point.

The repo supports macOS bash 3.2 (`bin/orca-lc`'s while-read loop instead of `mapfile`; `tests/leak-check.test.sh`'s bash-3 checks), so `wait -n`, `mapfile` and associative arrays are off the table. Shell stays portable to Git Bash and BSD userland: no `find -printf`, no `stat` format flags.

## 1. `snapshot` skips `.git/objects`

`snapshot <dir>` lists every path with `find . -path '*/.git/objects' -prune -o -print` (equivalent wording is fine). In a fresh clone of this repo that removes 2,966 of the clone's 3,211 entries. The roughly 40 other `.git` entries (`config`, `HEAD`, `index`, `refs/`, `hooks/`, `packed-refs`) stay in the snapshot. A commit always moves a ref, and a config edit changes `config`, so "install left the checkout's git state alone" can still be shown with `snapshot`. The pruned directory itself is left out too, not listed as an empty `D` line.

No case today snapshots a directory where objects matter.

This narrows the issue's done item "`snapshot` never walks a clone's `.git`": about 40 `.git` entries are still walked, on purpose (decision Q1). The PR description says so, so that box is not read as unmet. `$HOME` never holds a `.git`, and `t_checkout_legacy_link`'s `$d/src` is the clone this targets.

## 2. Batched hashing in `snapshot`

The output format stays the same: one line per path, sorted with `LC_ALL=C sort` on the path:

- `L <path> -> <target>` for a symlink,
- `D <path>[ <mode>]` for a directory,
- `F <path> <sha256>[ <mode>]` for anything else,

where `<mode>` is the 10-character `ls -ld` permissions string, present only when `links_ok=1` and the path is not a link (as today).

How:

- One `find … -type f -exec "${hcmd[@]}" {} +` pass gives `<hash>  <path>` for every regular file. The merge splits that line at the first space and drops one leading space or `*` from the rest. A binary-mode hasher prints `<hash> *<path>`, as GNU `sha256sum` is documented to do by default on Cygwin/MSYS (Git Bash). Every path `find .` prints starts with `./`, so a leading `*` is never part of the path (decision Q26). `hcmd` is set once at the top of the file: `sha256sum` when `command -v sha256sum` finds it, else `shasum -a 256` (the same test `install.sh` uses). `h` uses `hcmd` too, so the test file itself also runs where only `shasum` exists. `t_shasum` keeps covering `install.sh`'s own fallback inside the sandbox; nothing changes there.
- When `links_ok=1`, one `LC_ALL=C find … ! -type l -exec ls -ld {} +` pass gives the modes. The path is everything after the eighth field.
- Symlinks are few. `readlink` per link is fine.
- `awk` (or a `join`-free shell merge) puts the three sources together by path and prints the lines above. Paths containing a newline or a backslash are not supported, which matches today's `while read -r` loop, which already breaks on a newline.
- The merge keeps its structure (Q19): one awk pass over the tagged lines, unchanged apart from how the `H` rule splits a hash line (Q26). Byte identity was shown before Q26, and again for that rule alone, with `sha256sum -b` against `sha256sum` (decision Q32). `snapshot`'s header comment gets a worked example instead: one tagged input line for each of `D`, `H`, `L` and `M` for the same few paths, and the output lines they merge into, with the eight `ls -ld` fields an `M` line drops before the path marked. The comment also says that a path that is not a directory, a regular file or a link (a fifo, socket or device) prints no line. The old loop gave such a path an `F` line, but no case creates one, and the old `h` would have blocked reading a fifo (decision Q19).

Done when `snapshot` of the same tree gives byte-identical output before and after the change. Apply checks this once on a sandbox `$HOME` and on a clone with `.git/objects` taken out of the old output.

## 3. The case runner in `tests/lib.sh`

```
run_case <label> <cmd> [args…]   # start <cmd args…> as a job; its output prints later, whole, after <label>
cases_done                       # wait for every started job, print what is left, fold failures into fails
```

- `run_case` starts job `<n>` in the background as `( trap - INT; ( _rc_job=1; fails=0; "$@"; exit $(( fails > 99 ? 99 : fails )) ) 7>&2 > "$TMPDIR/.cases/<n>.out" 2>&1; echo $? > "$TMPDIR/.cases/<n>.st"; : > "$TMPDIR/.cases/<n>.done" )`. The inner subshell runs the case; the outer one writes the status to `<n>.st` and then creates an empty `<n>.done`. `.st` is complete before `.done` exists, so a reader that waits for `.done` never reads a half-written status (decision Q28). From the moment the buffer dir exists (made when `lib.sh` is sourced) the runner uses builtins only, since a case may run with a `PATH` of stubs, as the temp-safety fixtures do; that is why `: >` replaces `mv` (decision Q33). Fd 7 is the file's own stderr inside a job, and `_rc_job` tells `stop_file` it runs in one: `stop_file` prints its `FAIL` line to fd 7, because the group KILL that follows means the job's buffer is never printed (decision Q34). It writes the marker after the inner one ends, however it ends: a normal end, an early `exit <s>` (counts `s`), or an EXIT trap the case set itself (`one`'s body sets one), which cannot skip the marker because it lives in the inner subshell. A killed inner subshell writes its signal status (128+), which counts as a failure.
- Status: the job's status is read from its `.done` marker, never from `wait`. It is capped at 99 and added to the caller's `fails`, exactly as `one` does today. `wait <pid>` is used only to block.
- Counting and finished check: a job is *finished* when its `.done` marker exists, and *running* when it was started and has no `.done` marker. A job that finished but is not yet printed does not hold a slot. `kill -0` is never used (a pid can be reused).
- One scan: a single helper, `_rc_scan`, walks the unprinted jobs once and sets both the running count and the oldest running job (empty when none) in variables, with no command substitution. It replaces `_rc_running` and `_rc_oldest`, which walked the same range twice (decision Q18).
- Killed job: if `wait <pid>` returns and the job still has no `.done` marker (its outer subshell was killed before writing it), the runner writes `  FAIL: case job ended without a status` to its `.out`, `1` to its `.st`, and an empty `.done`. The job then counts as a failure and the runner never waits on it forever. This fallback stays untested (decision Q22).
- Ctrl-C: each job's outer subshell starts with `trap - INT`. A background job in a non-interactive shell ignores SIGINT, so without it Ctrl-C would stop the runner and leave its jobs running. The code comment at the line says so (decision Q21).
- Throttle: before starting a job, `run_case` first prints, in start order, every finished job from the oldest unprinted one up to the first one still running. Then, while `ORCA_TEST_JOBS` jobs are running, it waits for the oldest running job (`wait <pid>`) and prints again the same way. No polling and no `wait -n` (bash 3.2). The cost: while it waits on the oldest running job, a later job that finishes leaves its slot idle until the oldest ends.
- Printing a job: `<label>` on its own line, then its `.out` whole.
- `cases_done` waits for every remaining job in start order and prints each one. With no jobs started it does nothing.
- Return value: `run_case`, `cases_done`, and so `one`, always return 0, as `one` does today (`fails=$((fails + $?))` returns 0). Failures travel only through `fails`. So `[ $links_ok = 1 ] && one t_perms copy || echo …` (`tests/install.test.sh:603`) never prints a false SKIP.
- Top-level output: anything a file prints outside `run_case` prints at once, ahead of buffered case output. `install.test.sh` has one such line, the SKIP at line 603. It becomes `if [ $links_ok = 1 ]; then one t_perms copy; else run_case "-- t_perms (copy)" echo "  SKIP state permissions: modes unreliable"; fi`, so the SKIP prints in order, under its own label. Any other top-level `echo` a file adds later between `run_case` calls goes through `run_case` the same way. A one-line comment above that `if` says why the SKIP goes through `run_case`: so it prints in order with the buffered case output (decision Q20).
- `ORCA_TEST_JOBS=1` uses the same code path, starting a job and then waiting for it. Cases then run one after another, as today, with each case's output printed whole.
- Private state: each job is a subshell with its own sandbox. The buffer directory is under the file's private `TMPDIR`. Nothing is shared between jobs except reads of `$ORCA_SRC`. `git clone` from a checkout is safe to run concurrently.
- `install.test.sh`'s `one` becomes a thin wrapper: `run_case "-- $c ($m)" <body> "$c" "$m" "$@"`, where the body, `one_body` in `tests/install-lib.sh` (where #347 moved the install helpers), is `sandbox "$m" || exit 0; trap 'safe_rm "$d" || stop_file "one: kept the sandbox $d"' EXIT; "$c" "$@"`. `sandbox` takes `$d` from `temp_dir` and marks it with the run's token, so `safe_rm` can delete it. `both` is unchanged. Cases that read stdin get it from their own process substitution (`IN=- inst < <(…)`), so being in the background does not change them.

## 4. `tests/run.sh`

- **Job count.** If `ORCA_TEST_JOBS` is set, it must be a positive integer (`^[1-9][0-9]*$`). Otherwise `run.sh` prints `run.sh: ORCA_TEST_JOBS must be a positive integer, got '<v>'` to stderr and exits 1 before running any file. If it is unset or empty, the count is the first of `nproc`, `getconf _NPROCESSORS_ONLN`, `sysctl -n hw.ncpu` that prints a positive integer, else 1. Only the `nproc` step runs in the suite; the `getconf` and `sysctl` steps stay untested (decision Q24). The result is exported as `ORCA_TEST_JOBS`, so every file and its case runner see the same number. No core count appears anywhere in the code.
- **Files in parallel.** #347 rebuilt `run.sh` before this change landed: each file runs in an *anchor*, a `bash -c` started under `set -m` so it leads its own process group, which runs the test and ends by KILLing its whole group; `run.sh` owns every temp dir and deletes only through `safe_rm`. This change keeps all of that and runs files in *slots* (decision Q35):
  - A slot is a subshell of `run.sh` started as a plain background job, with no `set -m`, so it stays in `run.sh`'s group. It starts the file's anchor exactly as main's `run.sh` does (`set -m`, `wait %%`, then `safe_rm` of `$root/<n>`), and writes its entry's markers, `o<k>.done` last. Up to `ORCA_TEST_JOBS` slots run at once.
  - Each file named, skipped or not, is entry `k` of the output, in the order named; a counted file is also file `n`, whose dir is `$root/<n>`. `o<k>.done` marks an entry finished, `o<k>.bad` a counted failure, `o<k>.keep` a dir `safe_rm` refused or could not mark. Skip lines and early `FAIL` lines (missing file, `realpath` failed, syntax error) are entries too, so they print in order. The parent writes these entries itself, and a syntax-error entry carries `bash -n`'s own message (captured with `2>&1`) above its `FAIL: syntax error` line, so that message prints on `run.sh`'s stdout with the entry. Q36's live/buffered rule is about a slot running a file; no slot runs a file that fails `bash -n`, so the rule does not reach it (decision Q45).
  - The parent counts, throttles and prints as in section 3: an entry is running while it has no `o<k>.done`, the parent waits for the oldest running slot by pid, and prints each finished entry whole, in order. It keeps its own copy of the loop, because `run.sh` cannot load `lib.sh` (decision Q7, kept in Q23), with section 3's single `scan` (Q18) and the same killed-job fallback: a slot with no `o<k>.done` after `wait` gets `  FAIL: file job ended without a status` in its log, `o<k>.bad` and `o<k>.done` (decision Q29).
  - Output: a slot started when every entry before it has printed writes straight to `run.sh`'s output, so a lone file, or every file at `ORCA_TEST_JOBS=1`, prints as it runs; temp-safety's signal cases read their `ready` line live. Any other slot writes stdout and stderr to `$root/o<k>.log`, printed whole once the entries before it are. So a buffered file's stderr goes into its log and prints on `run.sh`'s stdout in its place, and a live file's stderr goes straight to `run.sh`'s stderr, as before this change (decision Q27, narrowed in Q36).
  - Signals: a slot traps the 19 signals `run.sh` traps; its handler KILLs its anchor through its own job table (`kill -KILL %%`), waits for it, sends the same signal to `run.sh`, and exits 128+n. INT is one of the 19, so a slot handles Ctrl-C through `slot_signal`; it sets no `trap - INT`, which before the rebuild onto #350 each file job set (decision Q21, corrected). `run.sh`'s handler TERMs every slot job (without job control a dead slot is sent nothing, so a reused pid is never hit), waits for each slot by its pid, prints what is buffered, then `safe_rm`s the root. It never runs a bare `wait`: run from a handler that broke into a wait for a slot that has since died, bash 5.3.9's bare `wait` loops forever on "pid N is not a child of this shell" (decision Q37). A refused or unmarked dir stops the slots and keeps the root, as #347's `keep_root`.
  - Pass or fail still comes from `<n>.ok`. Each file's printed output has the same lines as today's, starting with `== <file>`, followed by the same `FAIL:` lines. The `N/M test files passed` summary and the exit status do not change.
- **`cases_done`.** The sourced run becomes `. lib.sh; cd "$TMPDIR"; . <file>; cases_done; [ "$fails" = 0 ] && : > <marker>`, so no file can forget to collect its cases.
- **Early exit.** A file that `exit`s before its end never writes `.ok`, so it fails as today. Case jobs it left running are in the anchor's group, and the anchor's last act is to KILL that group, so they end before the slot's `wait %%` returns and before `safe_rm` deletes the file's dir. The window Q30 accepted, a case job reaching `sandbox`'s unchecked `mktemp -d` after its `TMPDIR` was removed, is closed: #347 is on main, `sandbox` takes its dir from `temp_dir`, which stops the file on a bad result, and no file dir goes while its group lives (decision Q38).
- **Two levels of parallelism.** With J jobs, up to J files run at once, and `install.test.sh` runs up to J cases inside its own slot. Only `install.test.sh` uses `run_case`, so the peak is about 2J processes at once: J−1 other files plus `install.test.sh`'s J cases. This is accepted (decision Q6, figure corrected in Q25): the other files are short and finish early. The before/after measurement shows whether this needs revisiting.
- **Timed checks under load.** Running files side by side puts load under the checks that have wall-clock bounds:
  - `tests/gate.test.sh:20`: a killed gate must return in under 5 s.
  - `tests/gate.test.sh:23`: the `gateTimeoutMin` 0.02 case (a 1.2 s limit) must end with status 124.
  - `signal_gate` (`tests/gate.test.sh:57-66`): 3 s for the pid file to appear, then 3 s for the pid to go.
  - `tests/handoff.test.sh:71-72` and `:83`: lock holders that sleep 1 s, with a 5 s wait for the holder to start. Load cannot make these fail. A slow writer finds the release mark either way. Load can only make them weaker, not flaky.

  They are not widened up front. Task 5.1 runs the whole suite five times in a row with the default job count, and once more with `ORCA_TEST_JOBS` at twice the core count. Any failure there is a defect of this change. It is fixed in this change by widening that check's margin (test-lock on, with the reason in the commit body), never by lowering the job count.

## 5. `tests/run.test.sh`

It writes small fake test files under its own `TMPDIR` and runs `"$ORCA_SRC/tests/run.sh"` on them, as a child process. It checks that:

- a slow file named first still prints first, ahead of a fast second file that ran beside it, and each file's output is whole (no interleaving). The fast file says whether its output is buffered, and the check expects `buffered`, which is how it catches a `run.sh` that runs files one at a time (decision Q41, "Waiting without timers" below);
- a file whose `run_case` job records a failure fails, and the run exits non-zero with `N-1/N test files passed`;
- inside one file, three `run_case` jobs (slow, fast, fast) print in order, each with its label, and `fails` equals the sum of their failures;
- inside one file, cases run in parallel: with `ORCA_TEST_JOBS=2`, an earlier case blocks on a fifo until a later case writes a mark into it, and prints that it saw it. If cases ran one at a time, the earlier case would get EOF instead, fail, and end, so the check fails without hanging (decision Q40, "Waiting without timers" below). This is the case-level twin of the file ordering check. It also catches a `lib.sh` that loses `ORCA_TEST_JOBS` and falls back to 1 (decision Q16);
- `ORCA_TEST_JOBS=1` runs jobs one after another: a marker each job writes on start and on end never overlaps;
- `ORCA_TEST_JOBS=0` and `ORCA_TEST_JOBS=abc` exit 1 with the message, running no file;
- a file that starts cases and never calls `cases_done` still has its failures counted, because `run.sh` calls `cases_done` for it.
- a case that sets its own EXIT trap and `exit 3`s early still counts 3, and `run_case … && echo ok || echo bad` prints `ok` for a failing job (`run_case` returns 0).

The fake files load `lib.sh` the way `run.sh` loads it for any test file, so the runner tested is the real one.

`run.test.sh` has no `wait_for` at all, and no `$RT/wait_for.sh`. Q17 had already removed the dead top-level copy. Q40 removes the poll itself: nothing in `run.test.sh` waits on a timer or gives up after a time.

### Waiting without timers

Each parallel check is proof that two jobs overlap. A serial runner is the bug the check exists to catch, and with one, the job a waiter waits on never starts. So a plain blocking wait would hang on exactly the failure it should report. Each check below is built so that a serial runner itself releases the waiter, and no timer is involved.

**Case level (`par.test.sh`, decision Q40).** The fake file:

```bash
mkfifo "$RT/par.fifo"
# The runner stops for a job only through wait (Q7: no polling). Closing fd 8 first makes that stop release w.
wait() { exec 8>&-; builtin wait "$@"; }
w() { local l=; read -r l < "$RT/par.fifo"; if [ "$l" = mark ]; then echo "w saw mark"; else fail "w: m had not started while w ran"; fi; }
m() { if { echo mark >&8; } 2>/dev/null; then echo "m wrote mark"; else echo "m: no writer"; fi; }
run_case "-- w" w
exec 8>"$RT/par.fifo"   # returns once w has opened the read end
run_case "-- m" m
```

- **The open.** `run_case "-- w" w` starts w before it returns, at any job count, because no job is running yet. w opens the fifo to read, and the file shell's `exec 8>` opens it to write. Each open blocks only until the other one happens, so both return. w's job was forked before fd 8 existed, so neither of its subshells holds a write end.
- **Parallel (pass).** With two jobs, `run_case "-- m" m` forks m without waiting, and m inherits fd 8. The fifo's only write ends are the file shell's fd 8 and m's copy. w reads EOF only after both are closed. m closes its copy only by exiting, after it writes `mark`. The file shell closes its copy only inside a `wait`, and its first `wait` comes after m's fork (in `cases_done`, or a later throttle). So w always reads `mark` first.
- **Serial (fail, no hang).** With one job at a time, `run_case "-- m" m` has to wait for w before it forks m. lib.sh waits for a job only through `wait` (`_rc_wait`; Q7), and here `wait` is the function. It closes fd 8, the fifo's last write end, before it blocks. w's read gets EOF, w fails with `w: m had not started while w ran` and ends, and the wait returns. m then runs without fd 8 and prints `m: no writer`. The run exits 1 with that output, and the check fails on both. The failing side, the runner that stopped for w, is what released the waiter.
- `wait` is a function only in `par.test.sh`'s own shell and its case jobs, where nothing else calls it. The anchor's last `cases_done` runs it once more: closing an fd that is already closed does nothing.

**File level (`slow.test.sh` / `fast.test.sh`, decision Q41).** At file level no event can release a waiter under a serial `run.sh`. The waiting file would be alone with `run.sh`. `run.sh` is a separate program, so the file cannot hook its `wait`. Any write end the file inherited is also held by its anchor's watcher, which never ends while the file runs. So the file-level check does not wait at all:

```bash
# slow.test.sh
echo slow-1; sleep 1; echo slow-2
# fast.test.sh
echo fast-1; if [ -f /dev/stdout ]; then echo "fast-2 buffered"; else echo "fast-2 live"; fi
```

`run.sh` gives a slot a log file for stdout when an earlier entry is still unprinted at its start, and gives it `run.sh`'s own stdout (here `rt`'s pipe) when every earlier entry is printed (Q36). So `buffered` proves that `fast.test.sh` started while `slow.test.sh` was still running, and the expected output (`slow-1`, `slow-2`, then `fast-1`, `fast-2 buffered`) proves that the two files ran side by side and still printed in the order named. A `run.sh` that ran files one at a time starts `fast.test.sh` only after `slow.test.sh` is printed, so the fast file prints `live` and the check fails. Nothing blocks, so nothing can hang. The `sleep 1` waits on no event and bounds nothing. It is a margin, like `three.test.sh`'s `sleep 1`: it keeps `slow.test.sh` running across the few milliseconds `run.sh` takes to start the next slot. Under extreme load the margin could run out, and then the check fails rather than hangs. Q15's rule covers that case: widen the margin. The user accepted this one `sleep 1` on 2026-12-23 (Q41).

### Keep-alive margins

Four other fake files sleep, in three margins, and nothing in `run.test.sh` waits on any of them (decision Q42):

- `three.test.sh`'s `sleep "$1"` (1 s for the `s` case) keeps the first case running after `f1` and `f2` end, so the check shows that cases still print in start order when later ones finish first.
- `seq.test.sh`'s `sleep 0.2` and `x.test.sh`/`y.test.sh`'s `sleep 0.3` keep each job running long enough that a throttle letting two run at once at `ORCA_TEST_JOBS=1` would overlap their `start`/`end` marks.

None of them bounds a wait, so load cannot make a check hang or flake: under load they can only make an overlap or an out-of-order finish less likely to show, never a false failure. `nodone.test.sh`'s `sleep 0.5` goes. It does nothing: `_rc_flush` adds a job's failures only inside `run_case` or `cases_done`, so without `run.sh`'s `cases_done` the file passes and the check fails whether the job sleeps or not (local review of the no-timers rebuild, should fix, `tests/run.test.sh:81`).

## 6. README

`README.md` line 173, after "Run the tests with `bash tests/run.sh`, or name files to run only those.", gets one sentence: files, and the cases inside `install.test.sh`, run in parallel, one job per CPU by default; set `ORCA_TEST_JOBS=N` to change that, and `ORCA_TEST_JOBS=1` to run them one at a time.

Two other README sentences change with it, both in the temp-safety paragraph at line 175 (decision Q43):

- The KILL caveat names the slot too: "a file whose wrapper process, or the runner's job that started it, alone gets a KILL, or a signal it does not trap, from outside". That is the slot-alone risk Q39 accepted (Risks).
- The rule against setting test variables by hand exempts the job count: "never set `TMPDIR`, `ORCA_TEST_TMP` or any other `ORCA_TEST_*` but `ORCA_TEST_JOBS` by hand", so the README does not forbid the variable the line-173 sentence tells the reader to set.

## Verification

Native Linux only.

- Before any change, on the base: `time tests/run.sh tests/install.test.sh`, and the gate's total time. After: the same commands on the same machine, with the default job count and with `ORCA_TEST_JOBS=1`. All four figures go in the PR description.
- `t_checkout_legacy_link` takes seconds, not minutes (its time appears in its case output when measured with `time`, or by timing that case alone).
- Every existing install case passes, with link cases running.
- Temporarily break one install case (flip one expectation): `run.sh` reports `install.test.sh` as failed and exits non-zero. Then revert.
- `orca-lc gate` passes.

Never run a test file directly (`bash tests/x.test.sh`). Use only `tests/run.sh`, `orca-lc test-affected`, or the gate.

## Risks

- **#347 window, closed.** Until #347 landed, a file shell that ended early while case jobs were still starting let `run.sh` remove `$root/N` before those jobs reached `sandbox`'s unchecked `mktemp -d` (local review of PR #342, should fix, `tests/lib.sh:79-91`). #347 is on main and this change is rebased onto it: `sandbox` takes its dir from `temp_dir`, and the anchor KILLs its group before the slot deletes the dir (Q38).
- **Process-group constraint.** `run_case` jobs must stay in the file's process group, so the anchor's KILL and `stop_file` reach them. The file shell never turns on `set -m` and never starts a job under `setsid`.
- **A slot KILLed alone leaves its anchor running.** A KILL, or a signal the slot does not trap, sent from outside `run.sh` to one slot (the OOM killer, for one) ends the slot without its handler, so its anchor and test run on. The parent's killed-job fallback marks the entry failed and moves on, and the root's delete at the end may then go under a test that still runs. This is the slot-level twin of the anchor-alone risk #347 accepted in `run.sh`'s comment; accepted (decision Q39).
- **A file stopped mid-cases loses its buffered cases.** When `stop_file` KILLs a file's group while case jobs run, the output those jobs buffered and had not yet printed is lost; only the `stop_file` line, on fd 7, survives. The file fails either way, and the line names why; accepted (decision Q39).
- **The parallel checks rest on runner facts.** The case-level check is released only because `_rc_wait` stops for a job with a plain `wait`, which resolves to `par.test.sh`'s `wait` function. A `builtin wait` or `command wait` there, or a `lib.sh` that waited some other way, would turn the serial-throttle failure into a hang, though the no-polling rule (Q7) forbids the obvious other way; a comment at `_rc_wait` says so (decision Q44). The check also relies on `exec 8>` blocking until w has opened the read end: a runner that had not started w by the time `run_case` returns would hang at that line. A `run_case` that ran its command in the foreground, with no `&`, would hang it too: the file shell would then be inside w, and no other process would be left to signal. That is a rewrite of §3, not the job-count regression Q16 names. The file-level check reads a slot's stdout type, which is `run.sh`'s live/buffered rule (Q36). Changing that rule changes this check in the same change (decisions Q40, Q41).

## Decisions

- All three fixes are in scope: skip `.git` content in snapshots, hash in batches, run in parallel — user (via orchestrator handoff).
- The parallel job count comes from the machine at run time (`nproc` / `getconf` / `sysctl`, then 1); no core count is ever hard-coded — user (via orchestrator handoff).
- Q1: `snapshot` skips only `.git/objects` at any depth. The rest of `.git` stays, so git-state changes stay provable — user (chose option c over skipping all of `.git` or narrowing one case).
- Q2: The case runner (`run_case`, `cases_done`) lives in `tests/lib.sh`, for reuse and so `run.test.sh` can test it — user.
- Q3: `run.sh` calls `cases_done` after loading each file and before checking `fails`; a file may call it earlier as a barrier — user (recommended, accepted).
- Q4: `run.sh` works out the job count once (`ORCA_TEST_JOBS` or the machine) and exports it as `ORCA_TEST_JOBS` to every file — user (recommended, accepted).
- Q5: An invalid `ORCA_TEST_JOBS` makes `run.sh` exit 1 with a message before running anything — user (recommended, accepted).
- Q6: Two levels of parallelism are accepted (about 2J processes at peak; first written here as J², corrected in Q25), with no shared job pool — user (recommended, accepted).
- Q7: The throttle waits for the oldest running job (no `wait -n`, no polling; bash 3.2), at both levels; `run.sh` has its own short loop because it cannot load `lib.sh` — user (recommended, accepted).
- Q8: Output is printed as each case or file finishes along with every earlier one, whole and in the original order — user (recommended, accepted).
- Q9: New `tests/run.test.sh` proves ordering, failure propagation, `ORCA_TEST_JOBS=1` and invalid-value rejection — user (recommended, accepted).
- Q10: Batched `find -exec <hash> {} +` and `find -exec ls -ld {} +` under `LC_ALL=C`, matched by path, with an unchanged output format; `sha256sum`, else `shasum -a 256` — user (recommended, accepted).
- Q11: `README.md` gets one sentence on `ORCA_TEST_JOBS` — user (recommended, accepted).
- Q12: No spec delta; this design is the record — user (recommended, accepted).
- Q13: A job's end is a `.done` marker written by an outer subshell and carrying the status. Running = started without `.done`; finished-but-unprinted jobs hold no slot — propose (proposal-review suggestion, no user question).
- Q14: `run_case`/`one` always return 0; the one top-level SKIP in `install.test.sh` goes through `run_case` to keep order — propose (proposal-review should-fix).
- Q15: Timed checks are not widened up front; 5.1 repeats the suite under load and any flake is widened in this change — propose (proposal-review should-fix).
- Q16: `run.test.sh` gets a case-level parallel check: an earlier case waits for a marker a later case writes (§5) — user ("apply the review"; PR #342 review, should fix, comment 4915890744, tests/run.test.sh:33).
- Q17: The dead top-level `wait_for` in `run.test.sh` goes; the helper is written once to `$RT/wait_for.sh` and sourced by the fake files that need it (§5; Q40 then removed the helper itself) — user ("apply the review"; PR #342 review, should fix, comment 4915890772, tests/run.test.sh:10).
- Q18: `_rc_running` and `_rc_oldest` merge into one scan, `_rc_scan`, and `run.sh`'s `running` and `wait_oldest` scan become one `scan` the same way (§3, §4) — user ("apply the review"; PR #342 review, suggestion, comment 4915890820, tests/lib.sh:78).
- Q19: `snapshot`'s awk merge is kept, and its comment gets a worked example plus a note that fifos, sockets and devices print no line (§2). Rewriting the merge would mean proving byte identity again — user ("apply the review"; PR #342 review, suggestion, comment 4915890782, tests/install.test.sh:70); the fifo/socket note is propose's call (comment 4915890799, tests/install.test.sh:66, which the reviewer calls acceptable). The behaviour is kept because no case makes such a path, and the old code would have blocked on a fifo.
- Q20: A code comment says why the t_perms SKIP goes through `run_case` (§3) — user ("apply the review"; PR #342 review, suggestion, comment 4915890829, tests/install.test.sh:616).
- Q21: `trap - INT` stays in `lib.sh` and `run.sh`, and §3 and §4 now record it. The comment the review asked for is already at `tests/lib.sh:88` and `tests/run.sh:53`, so no code change. Corrected after the rebuild onto #350: `lib.sh`'s `run_case` keeps the line and its comment (`tests/lib.sh:187-188`); `run.sh` has none, since a slot traps INT with the other 18 signals through `slot_signal` (§4) — propose (local review of the no-timers rebuild, round 2, spec pass, `design.md:190`). The review's point was that the design never asked for the line; without it, Ctrl-C leaves background jobs running — user ("apply the review"; PR #342 review, suggestion, comment 4915890864, tests/lib.sh:89 and run.sh:54).
- Q22: The killed-job fallback (lib.sh `_rc_wait`, run.sh `wait_oldest`) is kept and now in §3 and §4, still untested. Without it, a job killed before its marker would hang the run, and it fails closed. Triggering it in a test means killing the runner's own outer subshell from outside, which needs process lookups that are not portable (no `$BASHPID` in bash 3.2) — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890847, tests/lib.sh:76).
- Q23: `run.sh` keeps its own copy of the throttle loop, as Q7 decided; only the Q18 dedupe is applied inside it — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890809, tests/run.sh:37).
- Q24: The `getconf` / `sysctl -n hw.ncpu` job-count fallbacks and the test-side `shasum -a 256` fallback stay untested. A wrong CPU count only changes speed, since any value goes through the positive-integer check, so the suite stays correct. A missing `shasum` fails loudly where it is used, so it cannot pass in silence. Both were checked by hand. Testing them would mean faking a PATH without `nproc` or `sha256sum` around `run.sh` itself — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890882, tests/run.sh:14).
- Q25: §4's "up to J² processes" is corrected to about 2J, since only `install.test.sh` uses `run_case`. Q6's decision is unchanged — user ("apply the review"; PR #342 review, suggestion, comment 4915890903, design.md:59).
- Q26: `snapshot`'s merge splits a hash line at the first space and drops a leading space or `*`, so a binary-mode `sha256sum` (Git Bash) keeps both hash and mode (§2) — propose (local review of PR #342, suggestion, `tests/install.test.sh:85`).
- Q27: A file's stderr goes into its log (`2>&1`) and prints in order on `run.sh`'s stdout. This was already in the code and the PR body; §4 now records it — propose (local review of PR #342, suggestion, `tests/run.sh:56`).
- Q28: The done marker is written to `<n>.st` and renamed to `<n>.done` (the rename became `: > .done` in Q33). This was already in the code; §3 now records it — propose (local review of PR #342, suggestion, `tests/lib.sh:91`).
- Q29: `run.sh`'s killed-file fallback adds `  FAIL: file job ended without a status` to the entry's log whenever the slot has no `o<k>.done` after `wait`, with no `.ok` check (§4; wording corrected after the local review of the no-timers rebuild, suggestion, `design.md:184`), as `lib.sh`'s `_rc_wait` does for a case. The other differences between the two loops (files numbered from 1, cases from 0; when `shown` increments; `wait_oldest` reading `old`) stay, as Q23 decided. They cost reading time only — propose (local review of PR #342, suggestion, `tests/run.sh:37-59`).
- Q30 (closed by Q38): The window the parallel case jobs open into #347 is kept. #342 merges after #347 and rebases onto it, and its `run_case` jobs stay in the file's process group (see Risks) — user (2026-12-14; local review of PR #342, should fix, `tests/lib.sh:79-91`).
- Q31: The worked example in `snapshot`'s comment marks the size field with a single `^` under the `6` of the line above, not `^^` over its padding (§2) — propose (local review of PR #342, suggestion, `tests/install.test.sh:70`).
- Q32: §2's "the merge stays as written" contradicted Q26, which changed the `H` rule. It now says the merge keeps its structure (Q19) and only the `H` rule's split changed (Q26), with byte identity shown for that rule by task 7.1 — propose (round-2 review of the amendment vs apply's note after the rebase onto #350).
- Q33: `run_case` writes the status to `.st`, then `: > .done`, not `mv`; from the buffer dir on, the runner uses builtins only, because temp-safety cases run with a `PATH` of stubs. Q28's guarantee holds, since `.done` is created only after `.st` is written (§3) — apply, during the rebase onto #350.
- Q34: Inside a `run_case` job, `stop_file` prints to fd 7 (the file's stderr, set by `run_case`), flagged by `_rc_job`, so its line survives the KILL that drops the job's buffer (§3) — apply, during the rebase onto #350.
- Q35: `run.sh` runs each file in a slot on #350's anchor: slots stay in `run.sh`'s group, entries `o<k>` carry `.done`/`.bad`/`.keep`/`.log`, skip and early-`FAIL` lines are entries, and every delete goes through `safe_rm` (§4) — apply, during the rebase onto #350.
- Q36: Only a buffered slot sends stderr into its log; a slot started with every earlier entry printed writes straight through, so a lone file, or every file at `ORCA_TEST_JOBS=1`, prints live (temp-safety's signal cases read `ready` live). Narrows Q27 (§4) — apply, during the rebase onto #350.
- Q37: `run.sh` waits for slots by pid (`wait_slots`), never with a bare `wait`, which loops forever in a signal handler on bash 5.3.9 (§4) — apply, during the rebase onto #350.
- Q38: With #347 on main (PR #350), the window Q30 accepted is closed; Q30's merge-order risk is retired, and the process-group constraint stays (§4, Risks) — propose (orchestrator handoff after the rebase; Q30 had made the merge order the closing condition).
- Q39: Two risks of the slot design are accepted: a slot KILLed alone from outside leaves its anchor running, and a `stop_file` mid-cases loses the buffered unprinted cases, keeping only its own line (Risks) — apply, during the rebase onto #350.
- Q40: `run.test.sh` has no polling wait: `wait_for` and `$RT/wait_for.sh` go. The case-level parallel check waits on a fifo instead, and a serial runner's own `wait`, which the fake file defines as a function that closes the fifo's last write end first, gives the waiter EOF, so the check fails without hanging (§5, "Waiting without timers"). This replaces the earlier Q40, which kept the 10 s poll as an exception to the no-timers rule; its premise, that no event can end the wait under a serial runner, holds at file level (Q41) but not at case level, where the runner shares the waiter's shell — user (2026-12-23, overruling the earlier Q40: "goes for 2 and propose something to deal with the hangs without timers"; the no-timers rule from the PR #350 review, 2026-12-15); the mechanism is propose's.
- Q41: The file-level ordering check stops waiting. `slow.test.sh` runs for a 1 s margin, and `fast.test.sh` prints whether its stdout is a log file (`buffered`) or `run.sh`'s pipe (`live`). The check expects `buffered`, which catches a `run.sh` that runs files one at a time without any wait (§5). No timer-free wait can be released at file level: the waiter is alone with a separate `run.sh` whose `wait` it cannot hook, and its anchor's watcher holds every write end it inherits. The margin waits on no event. It is a timed margin in Q15's sense — propose (orchestrator handoff, 2026-12-23, carrying the user's answer to Q40); the user accepted the margin the same day: "OK, keep it" — user (2026-12-23).
- Q42: Three keep-alive margins in `run.test.sh` stay: `three.test.sh`'s `sleep 1`, `seq.test.sh`'s `sleep 0.2`, `x.test.sh`/`y.test.sh`'s `sleep 0.3`; nothing waits on them (§5, "Keep-alive margins"). `nodone.test.sh`'s `sleep 0.5` goes, since it does nothing — user (2026-12-23: "Keep 3, drop the 0.5 s"; local review of the no-timers rebuild, should fix, `tests/run.test.sh:32,59,65-66,81`).
- Q43: §6 records the two README edits apply made in the rebuild onto #350: "or the runner's job that started it" in the KILL caveat and "but `ORCA_TEST_JOBS`" in the never-set `ORCA_TEST_*` rule. Both are correct and kept — propose (local review of the no-timers rebuild, should fix, `README.md:175`, which asks to record them, not revert them).
- Q44: `_rc_wait` in `lib.sh` gets a one-line comment that it must call plain `wait`, because `run.test.sh`'s case-level check overrides `wait` to release its waiter; Risks states the runner facts the check relies on — propose (local review of the no-timers rebuild, suggestion, `tests/run.test.sh:46-50`, `tests/lib.sh:170`).
- Q45: A syntax-error entry captures `bash -n`'s message into the entry (`2>&1`), so it prints on `run.sh`'s stdout, before the entry's `FAIL: syntax error` line. Q36's rule that a live slot's stderr stays on `run.sh`'s stderr covers slots only, and no slot runs a file that fails `bash -n`; §4 records it — apply, during the rebase onto #350 (recorded by propose after the local review of the no-timers rebuild, round 2, spec pass, `tests/run.sh:247`).
