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
- The merge stays as written; its byte identity was already shown. `snapshot`'s header comment gets a worked example instead: one tagged input line for each of `D`, `H`, `L` and `M` for the same few paths, and the output lines they merge into, with the eight `ls -ld` fields an `M` line drops before the path marked. The comment also says that a path that is not a directory, a regular file or a link (a fifo, socket or device) prints no line. The old loop gave such a path an `F` line, but no case creates one, and the old `h` would have blocked reading a fifo (decision Q19).

Done when `snapshot` of the same tree gives byte-identical output before and after the change. Apply checks this once on a sandbox `$HOME` and on a clone with `.git/objects` taken out of the old output.

## 3. The case runner in `tests/lib.sh`

```
run_case <label> <cmd> [args…]   # start <cmd args…> as a job; its output prints later, whole, after <label>
cases_done                       # wait for every started job, print what is left, fold failures into fails
```

- `run_case` starts job `<n>` in the background as `( ( fails=0; "$@"; exit $(( fails > 99 ? 99 : fails )) ) > "$TMPDIR/.cases/<n>.out" 2>&1; echo $? > "$TMPDIR/.cases/<n>.st"; mv "$TMPDIR/.cases/<n>.st" "$TMPDIR/.cases/<n>.done" )`. The inner subshell runs the case; the outer one writes the status to `<n>.st` and then renames it to `<n>.done`, so a marker is never read half-written (decision Q28). It writes the marker after the inner one ends, however it ends: a normal end, an early `exit <s>` (counts `s`), or an EXIT trap the case set itself (`one`'s body sets one), which cannot skip the marker because it lives in the inner subshell. A killed inner subshell writes its signal status (128+), which counts as a failure.
- Status: the job's status is read from its `.done` marker, never from `wait`. It is capped at 99 and added to the caller's `fails`, exactly as `one` does today. `wait <pid>` is used only to block.
- Counting and finished check: a job is *finished* when its `.done` marker exists, and *running* when it was started and has no `.done` marker. A job that finished but is not yet printed does not hold a slot. `kill -0` is never used (a pid can be reused).
- One scan: a single helper, `_rc_scan`, walks the unprinted jobs once and sets both the running count and the oldest running job (empty when none) in variables, with no command substitution. It replaces `_rc_running` and `_rc_oldest`, which walked the same range twice (decision Q18).
- Killed job: if `wait <pid>` returns and the job still has no `.done` marker (its outer subshell was killed before writing it), the runner writes `  FAIL: case job ended without a status` to its `.out` and `1` to its `.done`. The job then counts as a failure and the runner never waits on it forever. This fallback stays untested (decision Q22).
- Ctrl-C: each job's outer subshell starts with `trap - INT`. A background job in a non-interactive shell ignores SIGINT, so without it Ctrl-C would stop the runner and leave its jobs running. The code comment at the line says so (decision Q21).
- Throttle: before starting a job, `run_case` first prints, in start order, every finished job from the oldest unprinted one up to the first one still running. Then, while `ORCA_TEST_JOBS` jobs are running, it waits for the oldest running job (`wait <pid>`) and prints again the same way. No polling and no `wait -n` (bash 3.2). The cost: while it waits on the oldest running job, a later job that finishes leaves its slot idle until the oldest ends.
- Printing a job: `<label>` on its own line, then its `.out` whole.
- `cases_done` waits for every remaining job in start order and prints each one. With no jobs started it does nothing.
- Return value: `run_case`, `cases_done`, and so `one`, always return 0, as `one` does today (`fails=$((fails + $?))` returns 0). Failures travel only through `fails`. So `[ $links_ok = 1 ] && one t_perms copy || echo …` (`tests/install.test.sh:603`) never prints a false SKIP.
- Top-level output: anything a file prints outside `run_case` prints at once, ahead of buffered case output. `install.test.sh` has one such line, the SKIP at line 603. It becomes `if [ $links_ok = 1 ]; then one t_perms copy; else run_case "-- t_perms (copy)" echo "  SKIP state permissions: modes unreliable"; fi`, so the SKIP prints in order, under its own label. Any other top-level `echo` a file adds later between `run_case` calls goes through `run_case` the same way. A one-line comment above that `if` says why the SKIP goes through `run_case`: so it prints in order with the buffered case output (decision Q20).
- `ORCA_TEST_JOBS=1` uses the same code path, starting a job and then waiting for it. Cases then run one after another, as today, with each case's output printed whole.
- Private state: each job is a subshell with its own sandbox. The buffer directory is under the file's private `TMPDIR`. Nothing is shared between jobs except reads of `$ORCA_SRC`. `git clone` from a checkout is safe to run concurrently.
- `install.test.sh`'s `one` becomes a thin wrapper: `run_case "-- $c ($m)" <body> "$c" "$m" "$@"`, where the body is today's subshell content (`sandbox "$m" || exit 0; trap 'rm -rf "$d"' EXIT; "$c" "$@"`). `both` is unchanged. Cases that read stdin get it from their own process substitution (`IN=- inst < <(…)`), so being in the background does not change them.

## 4. `tests/run.sh`

- **Job count.** If `ORCA_TEST_JOBS` is set, it must be a positive integer (`^[1-9][0-9]*$`). Otherwise `run.sh` prints `run.sh: ORCA_TEST_JOBS must be a positive integer, got '<v>'` to stderr and exits 1 before running any file. If it is unset or empty, the count is the first of `nproc`, `getconf _NPROCESSORS_ONLN`, `sysctl -n hw.ncpu` that prints a positive integer, else 1. Only the `nproc` step runs in the suite; the `getconf` and `sysctl` steps stay untested (decision Q24). The result is exported as `ORCA_TEST_JOBS`, so every file and its case runner see the same number. No core count appears anywhere in the code.
- **Files in parallel.** Each file's current block (the missing-file check, the `bash -n` check, the sourced run, the `.ok` marker, removing `$root/N`) runs as a background job with its stdout and stderr both going to `$root/N.log`, and writes `$root/N.done` as its last step, from an outer subshell as in section 3. The parent counts, throttles and prints exactly as in section 3: a file is running while it has no `.done` marker, the parent waits for the oldest running one, and prints each finished log whole in order. The parent keeps its own copy of the loop, because `run.sh` cannot load `lib.sh` (decision Q7, kept in Q23). That copy follows section 3's single scan: one `scan` sets the running count and the oldest running file, replacing `running` and the scan inside `wait_oldest` (Q18). It has the same killed-job fallback: a missing `.done` is written after `wait`, and with no `.ok` the file fails, with `  FAIL: file job ended without a status` added to its log so the output says why (decision Q29). It also has the same `trap - INT` with its comment. Pass or fail still comes from `.ok`. Each file's printed output has the same lines as today's, starting with `== <file>`, followed by the same `FAIL:` lines. One difference: a file's stderr, which used to reach the terminal directly, now goes into its log and prints on `run.sh`'s stdout in its place in that file's output. Otherwise a parallel file's stderr would interleave with other files' output (decision Q27). The `N/M test files passed` summary and the exit status do not change.
- **`cases_done`.** The sourced run becomes `. lib.sh; cd "$TMPDIR"; . <file>; cases_done; [ "$fails" = 0 ] && : > <marker>`, so no file can forget to collect its cases.
- **Early exit.** A file that `exit`s before its end never writes `.ok`, so it fails as today. Case jobs it left running finish on their own against a `TMPDIR` that `run.sh` then removes. They can no longer change the result, which is already a failure. This opens a narrow window into the open #347 bug: a case job that has not yet reached `sandbox`'s `mktemp -d` when its `TMPDIR` is removed gets an empty result, and `sandbox` does not check it. #347 closes it (see Risks and decision Q30).
- **Two levels of parallelism.** With J jobs, up to J files run at once, and `install.test.sh` runs up to J cases inside its own slot. Only `install.test.sh` uses `run_case`, so the peak is about 2J processes at once: J−1 other files plus `install.test.sh`'s J cases. This is accepted (decision Q6, figure corrected in Q25): the other files are short and finish early. The before/after measurement shows whether this needs revisiting.
- **Timed checks under load.** Running files side by side puts load under the checks that have wall-clock bounds:
  - `tests/gate.test.sh:20`: a killed gate must return in under 5 s.
  - `tests/gate.test.sh:23`: the `gateTimeoutMin` 0.02 case (a 1.2 s limit) must end with status 124.
  - `signal_gate` (`tests/gate.test.sh:57-66`): 3 s for the pid file to appear, then 3 s for the pid to go.
  - `tests/handoff.test.sh:71-72` and `:83`: lock holders that sleep 1 s, with a 5 s wait for the holder to start. Load cannot make these fail. A slow writer finds the release mark either way. Load can only make them weaker, not flaky.

  They are not widened up front. Task 5.1 runs the whole suite five times in a row with the default job count, and once more with `ORCA_TEST_JOBS` at twice the core count. Any failure there is a defect of this change. It is fixed in this change by widening that check's margin (test-lock on, with the reason in the commit body), never by lowering the job count.

## 5. `tests/run.test.sh`

It writes small fake test files under its own `TMPDIR` and runs `"$ORCA_SRC/tests/run.sh"` on them, as a child process. It checks that:

- a slow file named first still prints first, ahead of a fast second file, and each file's output is whole (no interleaving);
- a file whose `run_case` job records a failure fails, and the run exits non-zero with `N-1/N test files passed`;
- inside one file, three `run_case` jobs (slow, fast, fast) print in order, each with its label, and `fails` equals the sum of their failures;
- inside one file, cases run in parallel: with `ORCA_TEST_JOBS=2`, an earlier case waits (up to 10 s) for a marker that a later case writes, and prints that it saw it. If cases ran one at a time, the earlier case would time out and the check would fail. This is the case-level twin of the file ordering check. It also catches a `lib.sh` that loses `ORCA_TEST_JOBS` and falls back to 1 (decision Q16);
- `ORCA_TEST_JOBS=1` runs jobs one after another: a marker each job writes on start and on end never overlaps;
- `ORCA_TEST_JOBS=0` and `ORCA_TEST_JOBS=abc` exit 1 with the message, running no file;
- a file that starts cases and never calls `cases_done` still has its failures counted, because `run.sh` calls `cases_done` for it.
- a case that sets its own EXIT trap and `exit 3`s early still counts 3, and `run_case … && echo ok || echo bad` prints `ok` for a failing job (`run_case` returns 0).

The fake files load `lib.sh` the way `run.sh` loads it for any test file, so the runner tested is the real one.

`run.test.sh` has no top-level `wait_for`: the fake files run in a child `run.sh` and cannot see the test file's functions. It writes the helper once to `$RT/wait_for.sh`, and each fake file that needs it sources that file (`. "$RT/wait_for.sh"`). That replaces the dead top-level copy and the copy pasted into the `slow.test.sh` heredoc (decision Q17).

## 6. README

`README.md` line 173, after "Run the tests with `bash tests/run.sh`, or name files to run only those.", gets one sentence: files, and the cases inside `install.test.sh`, run in parallel, one job per CPU by default; set `ORCA_TEST_JOBS=N` to change that, and `ORCA_TEST_JOBS=1` to run them one at a time.

## Verification

Native Linux only.

- Before any change, on the base: `time tests/run.sh tests/install.test.sh`, and the gate's total time. After: the same commands on the same machine, with the default job count and with `ORCA_TEST_JOBS=1`. All four figures go in the PR description.
- `t_checkout_legacy_link` takes seconds, not minutes (its time appears in its case output when measured with `time`, or by timing that case alone).
- Every existing install case passes, with link cases running.
- Temporarily break one install case (flip one expectation): `run.sh` reports `install.test.sh` as failed and exits non-zero. Then revert.
- `orca-lc gate` passes.

Never run a test file directly (`bash tests/x.test.sh`). Use only `tests/run.sh`, `orca-lc test-affected`, or the gate.

## Risks

- **Merge order: #342 must not merge before #347.** Until #347 lands, a file shell that ends early (a fatal shell error or an outside signal) while case jobs are still starting lets `run.sh` remove `$root/N` before those jobs reach `sandbox`'s unchecked `mktemp -d` (local review of PR #342, should fix, `tests/lib.sh:79-91`). #347's proposal closes this. `sandbox` takes its dir from `lib.sh`'s `temp_dir`, which refuses an empty, non-directory or outside-`ORCA_TEST_TMP` result and TERMs the file's process group. And `run.sh` stops a finished file's leftover process group before removing its temp dir. #347's design has #342 rebase onto it: the install helpers move to `tests/install-lib.sh`, and `run.sh` runs each file as its own process group.
- **Process-group constraint.** `run_case` jobs must stay in the file's process group, so #347's group stop reaches them. The file shell never turns on `set -m` and never starts a job under `setsid`.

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
- Q17: The dead top-level `wait_for` in `run.test.sh` goes; the helper is written once to `$RT/wait_for.sh` and sourced by the fake files that need it (§5) — user ("apply the review"; PR #342 review, should fix, comment 4915890772, tests/run.test.sh:10).
- Q18: `_rc_running` and `_rc_oldest` merge into one scan, `_rc_scan`, and `run.sh`'s `running` and `wait_oldest` scan become one `scan` the same way (§3, §4) — user ("apply the review"; PR #342 review, suggestion, comment 4915890820, tests/lib.sh:78).
- Q19: `snapshot`'s awk merge is kept, and its comment gets a worked example plus a note that fifos, sockets and devices print no line (§2). Rewriting the merge would mean proving byte identity again — user ("apply the review"; PR #342 review, suggestion, comment 4915890782, tests/install.test.sh:70); the fifo/socket note is propose's call (comment 4915890799, tests/install.test.sh:66, which the reviewer calls acceptable). The behaviour is kept because no case makes such a path, and the old code would have blocked on a fifo.
- Q20: A code comment says why the t_perms SKIP goes through `run_case` (§3) — user ("apply the review"; PR #342 review, suggestion, comment 4915890829, tests/install.test.sh:616).
- Q21: `trap - INT` stays in `lib.sh` and `run.sh`, and §3 and §4 now record it. The comment the review asked for is already at `tests/lib.sh:88` and `tests/run.sh:53`, so no code change. The review's point was that the design never asked for the line; without it, Ctrl-C leaves background jobs running — user ("apply the review"; PR #342 review, suggestion, comment 4915890864, tests/lib.sh:89 and run.sh:54).
- Q22: The killed-job fallback (lib.sh `_rc_wait`, run.sh `wait_oldest`) is kept and now in §3 and §4, still untested. Without it, a job killed before its marker would hang the run, and it fails closed. Triggering it in a test means killing the runner's own outer subshell from outside, which needs process lookups that are not portable (no `$BASHPID` in bash 3.2) — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890847, tests/lib.sh:76).
- Q23: `run.sh` keeps its own copy of the throttle loop, as Q7 decided; only the Q18 dedupe is applied inside it — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890809, tests/run.sh:37).
- Q24: The `getconf` / `sysctl -n hw.ncpu` job-count fallbacks and the test-side `shasum -a 256` fallback stay untested. A wrong CPU count only changes speed, since any value goes through the positive-integer check, so the suite stays correct. A missing `shasum` fails loudly where it is used, so it cannot pass in silence. Both were checked by hand. Testing them would mean faking a PATH without `nproc` or `sha256sum` around `run.sh` itself — propose (PR #342 review, suggestion the reviewer calls acceptable, comment 4915890882, tests/run.sh:14).
- Q25: §4's "up to J² processes" is corrected to about 2J, since only `install.test.sh` uses `run_case`. Q6's decision is unchanged — user ("apply the review"; PR #342 review, suggestion, comment 4915890903, design.md:59).
- Q26: `snapshot`'s merge splits a hash line at the first space and drops a leading space or `*`, so a binary-mode `sha256sum` (Git Bash) keeps both hash and mode (§2) — propose (local review of PR #342, suggestion, `tests/install.test.sh:85`).
- Q27: A file's stderr goes into its log (`2>&1`) and prints in order on `run.sh`'s stdout. This was already in the code and the PR body; §4 now records it — propose (local review of PR #342, suggestion, `tests/run.sh:56`).
- Q28: The done marker is written to `<n>.st` and renamed to `<n>.done`. This was already in the code; §3 now records it — propose (local review of PR #342, suggestion, `tests/lib.sh:91`).
- Q29: `run.sh`'s killed-file fallback adds `  FAIL: file job ended without a status` to the file's log when it has no `.ok`, as `lib.sh`'s `_rc_wait` does for a case. The other differences between the two loops (files numbered from 1, cases from 0; when `shown` increments; `wait_oldest` reading `old`) stay, as Q23 decided. They cost reading time only — propose (local review of PR #342, suggestion, `tests/run.sh:37-59`).
- Q30: The window the parallel case jobs open into #347 is kept. #342 merges after #347 and rebases onto it, and its `run_case` jobs stay in the file's process group (see Risks) — user (2026-12-14; local review of PR #342, should fix, `tests/lib.sh:79-91`).
- Q31: The worked example in `snapshot`'s comment marks the size field with a single `^` under the `6` of the line above, not `^^` over its padding (§2) — propose (local review of PR #342, suggestion, `tests/install.test.sh:70`).
