Binding constraints, verbatim from the ORCA-347 handoff:

- "The regression tests must not be able to reach a real `rm` if they regress. A stub `rm` goes first on PATH and records its arguments, as the issue says. Review checks this."
- "Any experiment that reproduces the empty-`$d` path runs only with a stub `rm` or against a throwaway directory, never against a real HOME."
- "Never run `tests/install.test.sh` ad hoc with a hand-set TMPDIR or ORCA_TEST_TMP. Run tests only through orca-lc (gate / test-affected). Never stop, time out or background a running gate or `tests/run.sh`."

Every task in groups 1–6 edits files under `tests/`. Each one is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`. Groups 9 to 12 have their own heads below.

Where each Done-when item of issue #347 is covered:

| Done when | Tasks |
|---|---|
| `sandbox()` aborts on a failed, empty or non-directory `mktemp -d`, as a failure of the file, distinct from SKIP | 5.1 (test: 2.2) |
| The HOME and `CLAUDE_CONFIG_DIR` guards reject an empty `$d` and end the case | 5.1, 5.2, then 12.7: one shared check for both (test: 12.2's case 11) |
| No bare `rm -rf "$HOME"`; the 15 sites go through one checked helper | 5.3, then 9.9: the helper deletes nothing, and the harness deletes only through `safe_rm` (tests: 2.5, then 9.4's cases 7, 9 and 10); 12.10 keeps or drops case 7's rules by their mutations |
| `run.sh` checks its own `mktemp -d` and ends the running file on TERM, HUP and INT before removing `$root`; `lib.sh` refuses to start without an existing `$TMPDIR` | 3.1–3.4, 4.1 (test: 2.4), then 12.4: the stop KILLs the file's group at once through the job table, with no bound, and the test starts only once its watcher is ready (tests: 12.2's cases 14–18 and 20–23). Correction (13.12): 2.4 is case 6, the signalled runner; no case reaches lib.sh's TMPDIR refusal (lib.sh :10) |
| The other unchecked `$(mktemp …)` calls go through one `lib.sh` helper that exits on failure | 4.2, 4.3, 5.4, 6.1 (test: 2.5) |
| Regression tests for the unusable-TMPDIR sandbox and the TERM-ended runner, unable to reach a real `rm` | 2.1–2.4, 2.6, then 12.2: cases 15, 16 and 18 find no live process in the file's group at the delete; 12.0: no stub has a `command -v` path baked in, so an `rm` guard on PATH cannot loop the sandbox (case 19) |
| README or docs say the suite deletes and recreates its sandbox HOME, and what protects the real one | 7.1, then 9.10: since 2026-12-14 the suite never deletes a HOME, and the README says so; 12.12 names the signals, the #354 exception and only what case 7 checks |

## 1. Move

- [x] 1.1 Move `INSTALL_CMDS`, the `links_ok` probe, `wrap`, `stub`, `sandbox`, `guard`, `inst`, `one` and `both`, plus anything only they call, from `tests/install.test.sh` to a new `tests/install-lib.sh`, verbatim. `install.test.sh` sources it. Nothing else changes, and the move gets a commit of its own (design.md "The move"). Test lock as above.

## 2. Regression tests (written before the fixes)

- [x] 2.1 Create `tests/temp-safety.test.sh` with the containment from design.md "Containment":
  - `$TMPDIR/rmonly/rm` comes first on PATH for every nested `tests/run.sh`;
  - each fixture body runs with `PATH=$TMPDIR/stubs` alone: recording `rm`, `mkdir`, `git`, `cp`, `ln` and `chmod`, plus the case's `mktemp`;
  - `wrap` and `stub` are redefined to record;
  - link mode with `links_ok=1`;
  - no root skip.

  Test lock as above.
- [x] 2.2 Cases 1–4: `sandbox` with TMPDIR gone, and with `mktemp` giving empty output, a regular file, or a directory outside the fixture's root. Assert the marker is absent, the FAIL reason is printed, the nested run.sh reports a failure, and the stub log is clean (design.md "Cases"). Test lock as above.
- [x] 2.3 Case 5: a temp failure inside `$(new_repo)`, with `mktemp` printing a directory inside the test's TMPDIR but outside the fixture's root, never an empty one. Test lock as above.
- [x] 2.4 Case 6: for TERM, HUP and INT, a nested run.sh started under `set -m` with its output to a file gets the signal at its pid only. Assert the exit status is 128+signal, the fixture shell and its background child are gone the moment run.sh has exited, the marker is absent, and the log is clean. KILL any recorded pid still alive on failure. Test lock as above. (11.4 narrows that KILL to the child, after a group check.)
- [x] 2.5 Case 7: the tree check for `$(mktemp` and `rm -rf "$HOME"` in `tests/*.sh`, skipping its own file. Test lock as above. (9.4 widens it; the `reset_home` exception goes.)
- [x] 2.6 Run `orca-lc test-affected`. Confirm cases 1–7 fail before groups 3–6 and that the stub logs show it, and say so in the commit body. This run reproduces the empty-`$d` path and is safe only through 2.1's stubs.

## 3. Runner (`tests/run.sh`)

- [x] 3.1 Check `root=$(mktemp -d)`: non-empty and a directory, else `run.sh: mktemp -d failed` on stderr and exit 1, before the EXIT trap and before any file runs. Test lock as above.
- [x] 3.2 Start each file as `run_gate` does: `set -m`, `</dev/null &`, `pid=$!`, `set +m`, then wait with stderr dropped (design.md "One process group per file"). Test lock as above.
- [x] 3.3 Add the stop routine: TERM the group, poll up to 10s, KILL what is left, wait until the group is gone, clear `pid`. Trap TERM, HUP and INT: ignore repeats, run the stop routine if a file is running, exit 128+signal, and let the EXIT trap remove `$root` (design.md "Stopping a file"). Test lock as above. (10.3 bounds the wait after the KILL.)
- [x] 3.4 Run the stop routine before `rm -rf "$root/$total"` whenever the file's group outlives its shell. Test lock as above. (9.7 makes that delete `safe_rm`.)

## 4. `tests/lib.sh`

- [x] 4.1 Refuse to start unless `$TMPDIR` is an existing directory: FAIL line, exit 1. Test lock as above.
- [x] 4.2 Add `stop_file <reason>`: FAIL line on stderr, `kill -TERM -- "-$$"`, `exit 1`, builtins only (design.md "`stop_file <reason>`"). Test lock as above.
- [x] 4.3 Add `temp_dir <var>`: accept only a non-empty directory under `"$ORCA_TEST_TMP"/`, assign with `printf -v`, keep locals under the `_temp_dir_` prefix, and call `stop_file` otherwise. `new_repo` uses it. Test lock as above.

## 5. `tests/install-lib.sh`

- [x] 5.1 `sandbox`:
  - `temp_dir d`;
  - `stop_file` when the `mkdir`, the `git clone`, the `rm -rf` of the copied dirs or the `cp -R` fails;
  - the HOME check becomes `"$d"/?*` and stops the file;
  - the link-mode SKIP `return 1` stays as it is.

  Test lock as above.
- [x] 5.2 `guard`: reject an empty `$d` and anything not under `"$d"/?*`, then `fail` and exit the case subshell non-zero. Test lock as above.
- [x] 5.3 Add `reset_home` (design.md "`SANDBOX_HOME`, `point_home` and `reset_home`") and replace the 15 `rm -rf "$HOME"` sites as its table shows. :653, :655 and :845 are unchanged. Test lock as above. (9.9 replaces its `rm -rf`.)
- [x] 5.4 The `links_ok` probe uses `temp_dir _p`. Test lock as above. (9.9 drops its `rm -rf "$_p"`.)

## 6. Other `mktemp` sites

- [x] 6.1 Route the 26 remaining sites in 13 test files through `temp_dir`, using the forms in design.md "Call sites". Test lock as above.
- [x] 6.2 Run `orca-lc test-affected` and confirm cases 1–7 now pass. Say so in the commit bodies.

## 7. Docs

- [x] 7.1 `README.md` Contributing: add the paragraph from design.md "README" after the "Run the tests…" line.

## 8. Gate

- [x] 8.1 Run `orca-lc gate` in the foreground; it passes.

## 9. Extra safety (user decisions, 2026-12-14)

Binding constraint, verbatim from the 2026-12-14 handoff:

- "Until task 4 lands, nobody runs `orca-lc test-affected` on this branch: it fork-bombs. Task 4 must be the first task in the new group, and every test run before it is the gate only (`env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`, because #259 bites here). Say this at the head of the new group. The existing binding constraints still hold: stub `rm` first on PATH in the regression tests, no ad-hoc test runs, and never stop a running run."

"Task 4" is the handoff's decision 4, the fork-bomb fix: tasks 9.1 and 9.2 here. It lands when 9.3's gate passes. Until then, run tests only with `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate`, never `orca-lc test-affected`.

The `orca-lc` on PATH is the installed stable copy, not this branch's `bin/orca-lc`. On this branch, `test-affected` is made safe by 9.1, run.sh's refusal. 9.2's `testFiles` takes effect only after merge, install, and the follow-up that sets it in Orca's config. After 9.3, `test-affected` also passes the harness files (`run.sh`, `lib.sh`, `install-lib.sh`, `safe-rm.sh`). run.sh FAILs each as `not a test file`, so the run's exit status is 1. Read the per-file lines.

Every task in group 9 that edits a file under `tests/` is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`. The test lock covers the harness files too: testGlob matches any path under `tests/`.

Where each 2026-12-14 decision is covered (design.md "Decisions", "2026-12-14: extra safety"):

| Decision | Tasks |
|---|---|
| Handoff 1: `SANDBOX_HOME`; `reset_home` makes a new home and deletes nothing | 9.8, 9.9 (test: 9.4 case 10) |
| Handoff 2: every harness delete goes through `safe_rm` | 9.6, 9.7, 9.9 (tests: 9.4 cases 7, 9 and 12) |
| Handoff 3: marker and token | 9.6, 9.7, 9.9 (tests: 9.4 cases 9 and 12) |
| Handoff 4: no fork bomb | 9.1, 9.2 (tests: 9.1 case 8, 9.2 base.test.sh) |
| Handoff 5: case 7 widened | 9.4 (its own sample-line test) |
| Q1: `testFiles`; run.sh refuses non-test files | 9.1, 9.2 |
| Q2: the clone's dirs are moved, not deleted | 9.9 (test: 9.4 case 7, and install.test.sh as before) |
| Q3: the probe deletes nothing | 9.9 (test: 9.4 case 7) |
| Q4: `guard` checks HOME | 9.9 (test: 9.4 case 11) |
| Q5: the HOME `rm` pattern | 9.4 |
| Accepted points 1–6 | 9.6–9.9 |
| README | 9.10 |

- [x] 9.1 run.sh refuses a non-test file (design.md "The fork bomb"). Test lock as above.
  - First, add case 8 to `tests/temp-safety.test.sh` (design.md "Cases"). Its inputs are `plain.sh`, a `link.test.sh` symlink to it, and a passing `f.test.sh`, never run.sh itself.
  - Commit case 8 and run the gate (the head of this group). Confirm case 8 is the only failing case, and say so in the commit body.
  - Then make run.sh check each named file before `bash -n`: its name and its real path's name must end in `.test.sh`. Otherwise print `  FAIL: not a test file: <path>`, count the file as failed and never source it.
  - Test: case 8.
- [x] 9.2 `testFiles` in `orca-lc test-affected` (design.md "The fork bomb"). Test lock as above for `tests/base.test.sh`.
  - Add the cases to `tests/base.test.sh` first, as design.md describes:
    - (a) only the matching file reaches the recording `testCommand`, and the others are named as left out;
    - (b) nothing left: the stub is never called, and the exit status is 0;
    - (c) an invalid regex: non-zero, and the stub is never called.

    The `testCommand` is a recording stub, never `tests/run.sh`.
  - `cmd_test_affected` filters with `grep -E` on `cfg '.testFiles'`: it prints the left-out line, prints the no-files message when nothing is left, and dies on an invalid regex. An absent or empty key changes nothing.
  - `applyChecks`, all in this task:
    - README.md config table: a `testFiles` row, and the `testCommand` row updated;
    - `orca.example.json`: `"testFiles": "\\.test\\.tsx?$"` after `testCommand`;
    - `init_defaults`: `testFiles: ""` in the same position (init.test.sh case 1 checks the key order);
    - the `test-affected` help line names `testFiles`;
    - docs/daily-use.md:91.
  - Tests: base.test.sh (a)–(c); cases 4 and 14 cover the absent key; init.test.sh case 1 covers the key order.
- [x] 9.3 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground; it passes. The fork-bomb fix has landed: from here, `orca-lc test-affected` is allowed.
- [x] 9.4 Regression cases, written before 9.6–9.9 and with the existing containment (design.md "Cases"). Test lock as above.
  - Add `mv` to the kit's recording stubs.
  - Case 7, widened:
    - the HOME matcher and the harness matcher, each checked against its sample lines first;
    - the `reset_home` allow entry removed;
    - the `$(mktemp` check and its allow-list unchanged.
  - Case 9: `safe_rm`'s refusals and its one accepted delete.
  - Case 10: `reset_home` deletes nothing.
  - Case 11: `guard` refuses a HOME outside the sandbox.
  - Case 12: the markers, and run.sh's refusal when its file's marker is wrong.
- [x] 9.5 Run `orca-lc test-affected`. Confirm cases 7, 9, 10, 11 and 12 fail before 9.6–9.9, and that the stub logs show every `rm` they made went to the stub and named a path inside the test's own TMPDIR. Say so in the commit body. The run also prints the expected `not a test file` lines for the harness files (head of this group).
- [x] 9.6 Create `tests/safe-rm.sh` with `resolve_dir` and `safe_rm` (design.md "`safe_rm`"). All checks come before the one `rm -rf --` of the resolved path; the file uses builtins only, plus `rm` by its bare name. `safe_rm` is written with `safe_rm() {` and a closing `}` at column 0, so case 7 finds it. Test lock as above. Test: case 9.
- [x] 9.7 run.sh (design.md "Marker, token and the run's env" and "Temp root"). Test lock as above.
  - Source `safe-rm.sh`.
  - Export `ORCA_TEST_REAL_HOME` (its own HOME, resolved), then the token, then `ORCA_TEST_ROOT`.
  - Resolve `${TMPDIR:-/tmp}` into `base` and require the root strictly under it.
  - Mark the root before the EXIT trap, and mark each `$root/<n>`.
  - Replace both `rm -rf` calls with `safe_rm`; any refusal keeps `$root`, prints it and exits 1.

  Test: cases 9 and 12, and the whole suite.
- [x] 9.8 lib.sh: source `safe-rm.sh`; refuse to start unless `ORCA_TEST_REAL_HOME`, `ORCA_TEST_ROOT` and `ORCA_TEST_TOKEN` are set; `SANDBOX_HOME=$TMPDIR/home` and `export HOME=$SANDBOX_HOME`. install-keep.test.sh's start check still holds. Test lock as above. Test: case 10 and the whole suite.
- [x] 9.9 install-lib.sh (design.md "Harness deletes", "`SANDBOX_HOME`, `point_home` and `reset_home`" and "`guard`"). Test lock as above.
  - Add `point_home`, and have `sandbox` call it.
  - `sandbox` marks `$d` right after `temp_dir d`, and moves the clone's four dirs into `$d/clone-dirs/` instead of deleting them.
  - The `links_ok` probe drops its `rm`.
  - `one()`'s trap becomes `safe_rm "$d" || stop_file …`.
  - `reset_home` makes `$d/home.<n>` and calls `point_home`, with no `rm`. The 15 call sites stay as they are.
  - `guard` adds the resolved-HOME check.

  Tests: cases 7, 10 and 11, and install.test.sh (its HOME listings and snapshots see no marker).
- [x] 9.10 README.md Contributing: rewrite the #347 paragraph as design.md "README" says, and fix any comment in `tests/` that still says the suite deletes a HOME (test lock as above for those).
- [x] 9.11 Run `orca-lc test-affected` and confirm cases 7–12 pass, and base.test.sh's `testFiles` cases too. Say so in the commit bodies.
- [x] 9.12 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground; it passes.

`testFiles` left this change for #301 on 2026-12-15 (task 12.3), and with it this group's config follow-up.

## 10. Bounded stop (PR #350 local review, 2026-12-14)

Binding constraints, verbatim from the handoff of the PR #350 local review:

- "**Test runs.** Gate runs use `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` (#259). test-affected is safe on this branch now, but exits 1 with "not a test file" lines for the harness files; it reads per-file lines."
- "**Containment.** Stub `rm` first on PATH in regression fixtures. No ad-hoc test runs. Never stop a running run."
- "**Final gate.** The last task is a gate pass on the final HEAD."

Every task in group 10 that edits a file under `tests/` is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`.

Where each decision of the PR #350 local review is covered (design.md "Decisions", "2026-12-14: PR #350 local review"):

| Decision | Tasks |
|---|---|
| The wait after the KILL is bounded: give up, name the group, keep the root, exit 1 | 10.1–10.4 (tests: case 13; case 6 for a normal stop) |
| design.md and proposal.md match the code | none: propose did it in this amendment |
| Left out this time | none |

- [x] 10.1 Case 13 in `tests/temp-safety.test.sh`, written before the fix (design.md "Cases", case 13). Test lock as above.
  - The nested run.sh inherits an exported `kill`. `kill -0` always succeeds. Every other call is logged to the kit log, with builtins only, then goes to `builtin kill` with the same arguments. Define and export it only in the subshell that execs run.sh.
  - run.sh's PATH: `$k/rmonly` first, then a `sleep` stub that sleeps 0.01s. The fixture body: `$k/stubs` plus a `sleep` stub that runs the real one, as in case 6.
  - The fixture records `$$`, `$ORCA_TEST_ROOT` and a background `sleep 47`'s pid, then ends normally.
  - Start run.sh as case 6 does and wait for it up to 60s. On overrun, fail and KILL its group.
  - Assert:
    - exit 1;
    - `run.sh: gave up on process group <shell pid>` and `run.sh: kept <root>` in the output;
    - a TERM, then a KILL, to `-<shell pid>` in the log;
    - no `rm` of the root or of a path in it;
    - a clean log;
    - the recorded pids gone within 5s; KILL any still alive.
  - Test: case 13.
- [x] 10.2 Run `orca-lc test-affected`. Confirm case 13 fails at its own 60s bound, that no recorded process is left running, and that every other temp-safety case passes. Say so in the commit body. The run also prints the expected `not a test file` lines for the harness files.
- [x] 10.3 run.sh's `stop_running` (design.md "Stopping a file"). Test lock as above.
  - After the KILL, poll 100 more times (10s).
  - If the group is still there, print `run.sh: gave up on process group <pid>: still there 10s after KILL` on stderr and call `keep_root`.
  - Update the comment above `stop_running` to match.

  Tests: case 13, and case 6 for a normal stop.
- [x] 10.4 Run `orca-lc test-affected`. Confirm case 13 and every other temp-safety case pass, and say so in the commit body.
- [x] 10.5 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground on the final HEAD; it passes.

## 11. Recorded pids (PR #350 local review round 2, 2026-12-14)

Group 10's binding constraints still hold: gate runs use `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` (#259); stub `rm` first on PATH in regression fixtures; no ad-hoc test runs; never stop a running run; the last task is a gate pass on the final HEAD. test-affected exits 1 with `not a test file` lines for the harness files; read the per-file lines.

Every task in group 11 edits `tests/temp-safety.test.sh`. Each one is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`.

Where each decision of round 2 is covered (design.md "Decisions", "2026-12-14: PR #350 local review round 2"):

| Decision | Tasks |
|---|---|
| Case 13 never signals a process outside its fixture | 11.1–11.4 |
| Case 6 gets the same check; `signal_gate` is follow-up #351 | 11.4; the Risks entry: none, propose did it |
| design.md states what a stop leaves | none: propose did it in this amendment |
| Ride-along text fixes | 11.3 (the leftover-check comment), 11.5 (the header line); the design.md ones: none, propose did them |

- [x] 11.1 Case 13's red step: the `live` check, written before the child ignores TERM (design.md "Cases", case 13). Test lock as above.
  - Before forwarding a call, the fake `kill` runs `builtin kill -0` on its last argument. After the argument lines it logs `kill<TAB>live` or `kill<TAB>gone`, with builtins only.
  - The log assertion expects a TERM, then a KILL, each to `-<shell pid>` and each followed by `kill<TAB>live`.
  - The comment's description of the log names the new line.
  - The fixture stays as it is.
  - Test: case 13.
- [x] 11.2 Run `orca-lc test-affected`. Confirm case 13 fails only on the KILL's `gone` line, because run.sh's TERM already ended the child, and that every other temp-safety case passes. Say so in the commit body. This run sends the old fixture's KILL once more, as every run since 10.1 has.
- [x] 11.3 Case 13's fixture: `trap '' TERM`, then `sleep 47 &` and its pid, then `trap - TERM`. Do not use a `( trap '' TERM; exec sleep 47 ) &` subshell. Test lock as above.
  - Rewrite case 13's comment to match design.md "Containment" and "Cases":
    - drop "the only real signals are run.sh's own, to the fixture's group";
    - say that run.sh's TERM and KILL both reach the fixture's group while it is alive, because the child ignores TERM;
    - say that the fake `kill -0` alone makes the leftover check run `stop_running`;
    - say that the child keeps the group alive for the KILL, and its pid serves the check that nothing is left.
  - Test: case 13.
- [x] 11.4 The recorded-pid checks in cases 6 and 13 (design.md "Containment", "Recorded pids"). Test lock as above.
  - A recorded pid still alive fails the case, as now.
  - The shell's pid gets no signal.
  - The child is KILLed only when `ps -o pgid= -p <child>`, spaces stripped, is the shell's pid. An unreadable or other group means no signal.
  - Update case 6's comment, which says any recorded pid still alive is KILLed, and case 13's last sentence, which says the same.
  - Tests: cases 6 and 13. A passing run never reaches these KILLs; pid reuse cannot be forced, so there is no red step.
- [x] 11.5 Rewrap temp-safety.test.sh's header comment to the block's width. Its fourth line runs to 162 characters. Words only, no meaning change. Test lock as above.
- [x] 11.6 Run `orca-lc test-affected`. Confirm case 13 (`live` for both signals), case 6 and every other temp-safety case pass, and that no `sleep 47` or nested run.sh is left. Say so in the commit body.
- [x] 11.7 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground on the final HEAD; it passes.

## 12. Excalimbito's PR #350 review (2026-12-15)

Binding rules, verbatim from the 2026-12-15 propose handoff:

- "The user's rule: nothing waits on a timer or timeout; an error is handled where it happens and signals back. No sleep loop, poll or time bound anywhere in what this change adds or keeps in run.sh, lib.sh, install-lib.sh and the cases this PR owns (case 6's polls belong to #352 and stay as they are here)."
- "A process group is signalled only while a process run.sh controls is alive in it (the anchor), never through a saved pid."
- "The held suggestions at the end of the decisions file are out of this round: do not act on them, even where a file you touch is nearby."

The held items, untouched even where a task edits the same file:

- `clone-dirs` and the probe dir (install-lib.sh :8-9, :43-46);
- `SANDBOX_HOME`, `sandbox`'s final HOME check (install-lib.sh :49) and `reset_home`'s checks (:76-80);
- temp-safety.test.sh :8's wording, and case 10's real PATH (:307-308);
- README's "never set `TMPDIR`";
- the small simplifications at run.sh :24, lib.sh :11-16 and run.sh :63-65. 12.4 changes what :63-65 print and count, nothing else there;
- design.md's length and the PR body.

Group 10's constraints still hold:

- Gate runs use `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` (#259), in the foreground.
- Regression fixtures have the stub `rm` first on PATH.
- No ad-hoc test runs: tests run only through `orca-lc test-affected` and the gate, never `bash tests/<file>.test.sh`.
- Never stop a running run.
- The last task is a gate pass on the final HEAD.

Until 12.4 lands, test-affected exits 1 with `not a test file` lines for the harness files; after it they are `SKIP` lines. Read the per-file lines.

Every task in group 12 that edits a file under `tests/` is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`. That includes the harness files and each temporary mutation in 12.9 and 12.10.

Where each decision is covered (design.md "Decisions", "2026-12-15: Excalimbito's PR #350 review", "2026-12-15: the proposal review", "2026-12-15: the second proposal review", "2026-12-15: the user's calls", "2026-12-15: the third proposal review", "2026-12-15: the fourth proposal review" and "2026-12-15: the fifth proposal review"):

| Decision | Tasks |
|---|---|
| Suggestion `testFiles`, option D: drop it; run.sh skips a non-test | 12.3, 12.4 (test: case 8) |
| Timer rule: KILL at once, no poll, no bound, no give-up | 12.4 (tests: cases 15, 16, 18) |
| Blocker 1: the anchor; signals only through `%%` | 12.4 (tests: cases 15, 16, 18; 12.9). The leader check: 13.5 (test: case 25) |
| Blocker 2: case 13, its overrun KILL and `kill_child` go | 12.1 |
| Should fix 1: `stop_file` KILLs; run.sh refuses TERM ignored on entry | 12.4 (test: case 17), 12.5 (cases 1–5 and 10 pass, but they pass with TERM too: the KILL is defence in depth, design.md Risks) |
| Should fix 2: the guard line in every test file | 12.6 (test: case 7) |
| Should fix 3: one handler for 19 signals, no EXIT trap | 12.4 (tests: case 6, case 15's TERM and USR1 runs; 12.9) |
| Should fix 4: no `$pid` | 12.4: no fix or test of its own; run.sh's waits are `wait %%` (proposal review, should fix 4) |
| Should fix 5: wording | 12.4, 12.5, 12.11, 12.12; proposal.md and design.md: none, propose did them |
| Should fix 6: one check for HOME and `CLAUDE_CONFIG_DIR` | 12.7 (test: case 11) |
| Should fix 7: the mktemp test and the stop-before-delete test | 12.2 (cases 14, 15), 12.9 |
| Should fix 8: settled by the timer rule | 12.1, 12.4 |
| Suggestion case 7, option A | 12.2, 12.10 |
| Proposal review, should fix 1: the test runs as a pipeline element, beside a watcher | 12.4 (tests: case 6's INT round, which fails on bash 3.2 without it; cases 15, 16, 18) |
| Proposal review, should fix 2: what the change does to gate.test.sh | 6.1 made :28 `temp_dir HERDR_STUB` (done); 12.6 adds the guard line; `signal_gate` stays #351's |
| Proposal review, should fix 3: case 15's USR1 run and case 18 | 12.2, 12.9 |
| Proposal review, should fix 4: `wait %%` | 12.4 |
| Second proposal review, suggestion 1: the watcher's trap matters for INT | none: design.md text |
| Second proposal review, suggestion 2: INT and QUIT at their default only when run.sh has them there | none: design.md and proposal.md text |
| Second proposal review, suggestion 5: readonly `_anchor_*` names | 12.4 (test: case 23; 12.9) |
| Proposal review, suggestions D, E, F | 12.2 and 12.9 (D), 12.4 (E), 12.10 (F); the rest is design.md text |
| User, call 1 (a): the anchor's handshake on its pipeline's own pipe | 12.4 (tests: case 20; cases 16 and 18 against the handshake anchor; 12.9) |
| User, call 2 (a): the wrap hand-off, its two gaps in Risks | 12.0 (test: case 19; 12.9) |
| User, call 3 (a): one shared stub writer at all seven sites | 12.0 |
| Third proposal review, should fix A: the handler's messages reach run.sh's stderr; `wait %% 2>/dev/null` | 12.4 (test: case 21; 12.9) |
| Third proposal review, should fix B: the test's `</dev/null` | none: design.md Risks, "Protections no case can fail"; no case ends under its mutation |
| Third proposal review, should fix C: the handler ignores repeats; the anchor's readonly names | 12.4 (tests: cases 22 and 23; 12.9) |
| Third proposal review, suggestions S1 and S2: the writer refuses a name that is not a shell name, and quotes each candidate | 12.0 (test: case 19's shape 4 and its quoted dir; 12.9) |
| Third proposal review, suggestion S3: the PATH order | none: design.md text |
| Third proposal review, suggestion S4: the base by merge-base, not a sha | 12.3 |
| Fourth proposal review, should fix D: `safe_rm`'s locals prefixed, so a handler run inside it reads run.sh's `root` and `base` | 12.4 (test: case 24; 12.9) |
| Fourth proposal review, suggestion S5: the anchor's `Killed` line when a signal lands as it dies | none: design.md text and Risks, "A finished job not yet reported" |
| Fourth proposal review, suggestion S6: no redirection on a compound command run.sh can be inside; `safe_rm`'s token read as a simple command | 12.4. No case: the signal has to land inside the read of one small file (the review's strace on 5.3; design.md Risks, "Protections no case can fail") |
| Fifth proposal review, suggestion S7: no redirection on a function call run.sh can be inside | 12.4's text check. No case: no such call is written (design.md Risks, "Protections no case can fail") |
| Fifth proposal review, suggestion S8: a signal during the root's own delete keeps the root | none: proposal.md's requirement and design.md Risks, "A signal during the root's own delete" |
| Fifth proposal review, suggestion S9: design.md's opening | none: design.md text |
| Fifth proposal review, suggestion S10: the token read among the protections no case can fail | none: design.md Risks, "Protections no case can fail" |

- [x] 12.0 The stub writer (design.md "The stub writer"), before any run in this group. Test lock as above.
  - lib.sh: `wrap_at <file> <name> [<body>]` as design.md describes it: the walk of the caller's PATH at write time, the `/bin/sh` stub that steps through its candidates by the `_orca_wrap_<name>` marker, the 126 line with none left and the 127 line with none at all. It refuses a name that is not a shell name with `wrap: <name>: not a shell name`, writes nothing and returns 1, and it writes each candidate inside `'…'` with each `'` as `'\''`. Apply picks the final name. The writer names no path and no tool, and runs no `rm`. The held lines :11-16 stay as they are.
  - The seven sites in design.md's table move to it: install-lib.sh's `wrap` (:11) and copy mode's `ln` (:33-35), install.test.sh's `t_shasum` (:540-541), `t_symlink_nof` (:571-572) and `t_crlf_jq` (:830-832, its `sed` in a directory of its own under `$d`, never `$d/bin`), and temp-safety.test.sh's `mktemp` and `sleep` stubs (:10) and its `cat` stub (:327). `wrap`'s unused second argument goes.
  - temp-safety.test.sh's fixture redefines `wrap_at` to record, beside `wrap` and `stub`, since copy mode calls it directly.
  - Case 19, as design.md describes it, with its stand-in guard that refuses a second entry, its four shapes, and its recording `rm` in a dir whose name holds a `'`.
  - All of it is one commit, or nothing runs between its commits. Until every site is moved, a run that reaches install.test.sh loops on a host with an `rm` guard ahead on PATH, as apply's first run of 12.1 did.
  - Test: `orca-lc test-affected` after the last site. install.test.sh's copy cases end and pass, case 19 passes, and so does every other file the run reaches. `git grep -n 'command -v' -- tests/install-lib.sh tests/install.test.sh tests/temp-safety.test.sh` finds no `command -v` path written into a stub. Case 19 has no red run on the tree before this task, where any run that reaches install.test.sh can loop; its red runs are 12.9's and design.md's scratch runs. Say so in the commit body.
- [x] 12.1 temp-safety.test.sh: remove case 13 and its overrun KILL, `kill_child`, the case-13 exclusion in `outside()`, and case 6's `kill_child` call and the comment and pid lines that serve it. Case 6 keeps its polls, its signal to run.sh's pid, its overrun KILL and the check that a recorded pid still alive fails the case. Test lock as above.
  - Test: `orca-lc test-affected`, in 12.0's run, never before it: without 12.0, install.test.sh's copy cases loop through an `rm` guard ahead on PATH (apply's first run of this task). Case 6 and every other temp-safety case pass, and no `sleep 47` is left.
- [x] 12.2 temp-safety.test.sh: the red tests, written before their fixes (design.md "Cases"). Test lock as above.
  - Case 7: keep the `$(mktemp` rule and add the backtick form; add the guard-line check over all 31 `tests/*.test.sh`, its own file included (design.md "Case 7"). The home-rm and harness-rm rules stay until 12.10.
  - Case 8: the skip version, with the plain-only and bare runs.
  - Case 11: the `CLAUDE_CONFIG_DIR` rows and the two recorded runs.
  - Cases 14, 15, 16, 17, 18, 20, 21, 22, 23 and 24, as design.md describes them. Case 15 runs once with TERM and once with USR1. Cases 21 and 22 are case 15's TERM run, each with its one change. Case 24's fixture starts no child and needs no fifo: its probe sends the TERM.
  - Cases 15, 16, 18, 21 and 22 make fresh fifos for each run and open them as `exec 9<>p1; exec 7<>P2; exec 8<P2; exec 7>&-`. Each sends `bye` on fd 9 once run.sh has exited, then closes fds 8 and 9. The children of cases 16 and 18 are shell functions, so bash 3.2 parses them.
  - None of these waits on a timer: cases 15, 21 and 22 read a fifo until `ready` or EOF, cases 16 and 18 wait on run.sh, whose fixture reads its child's `ready`, and cases 20, 23 and 24 wait on run.sh. Case 24's TERM comes from its probe, inside the file's own delete.
  - Test: `orca-lc test-affected`. Confirm each new or changed case fails on what design.md "Running the cases before their fixes" names: case 7 on the guard line, case 8 on the counted `FAIL: not a test file`, case 11 on the old `CLAUDE_CONFIG_DIR` check, case 17 on the missing refusal, case 15's USR1 run because the current run.sh does not trap USR1, case 20 because the current run.sh has no anchor, so the marker is written and the file passes, case 21 because the current run.sh's handler runs inside `{ wait "$pid"; } 2>/dev/null`, so neither `safe_rm: refused` nor `run.sh: kept` reaches `out`, case 23 because the current run.sh writes `"$3"` after sourcing and binds no readonly name, and case 24 because the current run.sh's EXIT trap runs the root's delete inside the file's own `safe_rm`, whose `base` hides run.sh's: exit 1 with `safe_rm: refused <root>: is not strictly under <root>` and `run.sh: kept <root>`. Cases 14, 16, 18 and 22, and case 15's TERM run, pass on the current run.sh; their red runs are 12.9. Say so in the commit body.
- [x] 12.3 Drop `testFiles` (design.md "The fork bomb"). `testFiles` is #301's.
  - `bin/orca-lc`, `orca.example.json` and `docs/daily-use.md` go back whole to the merge-base with main: `git checkout "$(git merge-base HEAD main)" -- <file>`. Their only change on this branch is `testFiles`.
  - README.md: the `testCommand` and `testFiles` rows (:139-140) go back to base's single `testCommand` row. The #347 paragraph stays.
  - base.test.sh: remove cases 15-17 and `tf_repo` (:163-195). Its `temp_dir` sites stay. Test lock as above.
  - Test: `git diff "$(git merge-base HEAD main)" -- bin/orca-lc orca.example.json docs/daily-use.md` is empty, `git grep -n testFiles` finds only openspec text, and test-affected runs base.test.sh green.
- [x] 12.4 run.sh (design.md "Runner"). Test lock as above.
  - Step 1 refuses to start when TERM is ignored on entry, with the captured probe `[ "$("$BASH" -c 'kill -TERM $$; echo ignored' 2>/dev/null)" = ignored ]`. Never `trap -p`, and never the probe as a plain command, which makes run.sh print `Terminated`.
  - No EXIT trap. The root goes through `safe_rm "$root" "$base" || keep_root` only at the normal end and in the handler. `keep_root` drops its `trap - EXIT`.
  - Each of the 19 signals is trapped on its own as `on_signal <n>`, after `kill -l <name>` knows it. The handler ignores all 19, stops the file with `kill -KILL %% 2>/dev/null; wait %% 2>/dev/null`, deletes the root, and exits 128+signal. Both waits carry their redirection on `wait` itself, never on a `{ …; }` group, so the handler keeps run.sh's stderr (design.md "Stopping a file").
  - safe-rm.sh, in the same commit as the handler (design.md "Signals" and "`safe_rm`"): every local of `safe_rm` carries a `_safe_rm_` prefix, its `resolve_dir` calls name the prefixed locals, and the token read is the simple command `read -r _safe_rm_t 2>/dev/null < "$_safe_rm_m"`. No function run.sh calls makes `root` or `base` local.
  - The anchor: `set -m`, the `"$BASH" -c` start with `</dev/null &`, `set +m`, `wait %% 2>/dev/null`. Inside it: first `readonly _anchor_lib=$1 _anchor_file=$2 _anchor_ok=$3 _anchor_sigs=$4`, so the test cannot change the marker path the anchor reads after sourcing it (design.md, the paragraph before the anchor's steps); then the leader check (`kill -0 -- -$$`, else `run.sh: <file> got no process group of its own; not run` and exit 1), a `kill -KILL 0` trap per listed signal, a foreground pipeline with the watcher on the left and the test side on the right, then `kill -KILL 0` last. The pipeline is design.md's ("One process group per file: the anchor", step 3). The watcher sets the same traps, writes `ready`, fills the pipe with `while printf '%0511d\n' 0; do :; done` and ends in `kill -KILL 0`. The test side runs `read -r _`, and on EOF prints `run.sh: <file>: its watcher ended before the test started; not run` on fd 4 and exits 1; otherwise it runs the test with stdin from `/dev/null`, its stdout and stderr on the anchor's fds 3 and 4, and fds 3 and 4 closed for the test itself, then `exit`. The pipeline's stderr goes to `/dev/null`. The test is never started with `&`, and there is no `trap - INT QUIT`.
  - `stop_running`, `pid`, the post-wait `kill -0 -- -$pid` and every poll go.
  - A non-test name prints `SKIP: <file> is not a test file` with the path as given, at column 0, uncounted and unsourced, after the missing-file check. The summary adds `, K skipped` when K is above 0. Exit 0 iff nothing counted failed and at least one file was given.
  - The comments say why each claim holds (should fix 5): signals reach the file's own group because they go only through `%%` while the anchor holds the group id.
  - Test: `orca-lc test-affected`; cases 6, 8, 9, 12, 14, 15 (both runs), 16, 17, 18, 20, 21, 22, 23 and 24 pass. run.sh has no `sleep`, no `$!`, no bare `wait`, no `{ wait`, no `trap … EXIT`, and no `kill -0` but the anchor's leader check. The anchor reads `$1`–`$4` only on its first line. Outside the anchor's own text, no `{ …; }` group, loop or other compound command in run.sh or safe-rm.sh carries a redirection, nor does any call of a function run.sh or safe-rm.sh defines (`safe_rm`, `resolve_dir`, `keep_root`, `on_signal` or any other), and `safe_rm` declares no local without its prefix.
- [x] 12.5 lib.sh `stop_file`: `kill -KILL -- "-$$"` in place of TERM, with design.md's comment ("`stop_file <reason>`"). Test lock as above.
  - Test: test-affected; cases 1–5 and 10 pass, and each stopped fixture counts as a FAIL. They pass with TERM in place of the KILL too, since the watcher turns a TERM into the group KILL, so they do not show the KILL; design.md Risks records it as defence in depth.
- [x] 12.6 The guard line (design.md "The guard line"). Test lock as above.
  - Put the exact line as the first line that is neither blank nor a comment in each of the 31 `tests/*.test.sh`. Header comments stay above it.
  - It replaces install-keep.test.sh's guard and its comment (:4-7) and install-config-dir.test.sh's (:1-2).
  - Test: test-affected; case 7 passes, and so does every file it reaches.
- [x] 12.7 install-lib.sh `guard`: one shared check for HOME and `CLAUDE_CONFIG_DIR`, with the nearest-existing-parent resolution and the messages in design.md "`guard`". Apply names the check's function. Test lock as above.
  - Test: case 11 passes, and install.test.sh's cases that set `CLAUDE_CONFIG_DIR` (:105, :126, :135-136, :154, :161, :163, :392, :474) still pass.
- [x] 12.8 Run `orca-lc test-affected`. Every temp-safety case passes, and every other file the diff reaches. Say so in the commit body of the last of 12.4–12.7.
- [x] 12.9 Show the new tests failing on their mutations. Each mutation is temporary: make it under the test lock, run `orca-lc test-affected`, copy the failing lines into the report, then `git checkout -- <file>`. Nothing is committed, and `git status --short tests/` is clean after each.
  - Should fix 7, mktemp: run.sh's mktemp checks replaced by `rr=$root`. Case 14 fails: shapes 1 and 2 on the message (`cannot mark`), and shape 3 runs the file and marks `$k/outside`.
  - Should fix 7, stop: in run.sh's handler, the root's `safe_rm` moved before the stop. Both of case 15's runs fail with a `LIVE` line.
  - The proposal review's should fix 3, USR1: run.sh traps only TERM, HUP and INT. Case 15's USR1 run fails: exit 138 with no `none` line for the root. Its file runs on until the test's `bye` ends the child.
  - The anchor without its last `kill -KILL 0` and the watcher without its PIPE trap, together. Case 16 fails with a `LIVE` line. The child it leaves holds `p1` on its own fd 9, so it never sees EOF; the test's `bye` after run.sh has exited ends it. Either one alone is not a mutation case 16 can see (design.md Risks, "Protections no case can fail").
  - The proposal review's should fix 3, the group signal: no `kill -KILL 0` trap in the anchor or in its watcher. Case 18 fails with a `LIVE` line, and the test's `bye` ends the child. Neither trap alone is a reliable mutation (design.md Risks, "Protections no case can fail").
  - run.sh without the TERM refusal. Case 17 fails.
  - The old one-line `wrap`, written in case 19's own call in place of its `wrap_at "$k/sb/rm" rm`. Shapes 1 and 2 fail with exit 97 and `standin: entered twice`. Never put the old writer in lib.sh: there it writes install.test.sh's wraps too, and this run reaches install.test.sh, whose copy cases would loop through an `rm` guard ahead on PATH.
  - lib.sh's writer keeping only its first candidate. Case 19's shape 1 fails with exit 126 in place of 0. With an `rm` guard ahead on PATH, install.test.sh's `rm` then exits 126 and its cases fail loudly; nothing loops.
  - The anchor's test side without its `read -r _`. Case 20 fails: the marker is written and the file passes.
  - lib.sh's writer without its name check. Case 19's shape 4 fails: the writer returns 0 and writes `$k/sb/a-b`.
  - lib.sh's writer writing each candidate without escaping its `'`. Case 19's shape 1 fails: the stub exits 2 on a syntax error.
  - The third proposal review's should fix A: run.sh's wait for the anchor in its file loop back as `{ wait %%; } 2>/dev/null`. Case 21 fails: exit 1 with neither `safe_rm: refused` nor `run.sh: kept` in `out`.
  - Its should fix C, the ignore: the handler without its first step. Case 22 fails: exit 129 and two probe lines for the root.
  - Its should fix C, the readonly names: the anchor writing `: > "$3"` after sourcing, its readonly line kept. Case 23's fixture 1 fails: the file is a FAIL. Then the anchor's first line binding plain names, without `readonly`. Case 23's fixture 2 fails: no `readonly variable`, and `$k/elsewhere` is written.
  - The fourth proposal review's should fix D: `safe_rm`'s `_safe_rm_base` named `base` again, in its `local` line and at each use. Case 24 fails: exit 1 with `safe_rm: refused <root>: is not strictly under <root>` and `run.sh: kept <root>`, and no probe line for the root.
  - Not a mutation here: the anchor's test side without its `</dev/null`. Under it case 16 never ends (design.md Risks, "Protections no case can fail").
  - The report lists, per mutation, the diff and the failing output lines. The reply to should fix 7 quotes the first two, the reply to the proposal review's should fix 3 quotes the USR1 and group-signal ones, the replies to the third proposal review's should fix A and C quote cases 21, 22 and 23's, and the reply to the fourth proposal review's should fix D quotes case 24's.
  - Correction (13.12): the runs went through `tests/run.sh tests/temp-safety.test.sh`, not `orca-lc test-affected`, and the record, the body of commit 9b3f003, gives one line per mutation saying which case failed and how, not the diff and the failing output lines.
- [x] 12.10 Case 7's dropped rules (design.md "Case 7"). Run each mutation as 12.9 does, and record which case fails or that none does. Keep the checks before each mutated line, so a mutation can only reach a dir inside the file's own root.
  - Home rule:
    - M1: `reset_home` back to `rm -rf "$HOME"`: its last three lines (:81-83) replaced by `case $HOME in "$d"/?*) rm -rf "$HOME" && mkdir "$HOME";; esac`. Its checks at :76-80 stay before it. Expected: case 10.
    - M2: install.test.sh :264's `reset_home` replaced by the same `case` line.
  - Harness rule:
    - M3: `one()`'s trap (install-lib.sh :99) set to `rm -rf "$d"`.
    - M4: run.sh's per-file delete replaced by `rm -rf "$root/$total"`.
    - M5a: run.sh's root delete at the normal end, `safe_rm "$root" "$base" || keep_root`, replaced by `rm -rf "$root"`.
    - M5b: the same root delete in the signal handler, `on_signal`, replaced the same way.
    - M6: the `links_ok` probe (install-lib.sh :9) ends with `rm -rf "$_p"`.
    - M7: `sandbox`'s `mv` into `clone-dirs` (:45-46) replaced by `rm -rf` of the same four dirs.
  - A rule goes, with the samples self-test and, for the harness rule, the function tracker, only when every mutation listed for it fails a case other than case 7. Otherwise it stays as it is. Test lock as above.
  - The report lists each mutation, the case that failed or `none`, and what happened to each rule.
  - Test: test-affected; case 7 passes.
  - Correction (13.12): the runs went through `tests/run.sh tests/temp-safety.test.sh tests/install.test.sh`, not `orca-lc test-affected`, and the record, the body of commit 421f889, gives one line per mutation naming the cases that failed, not the diffs.
- [x] 12.11 Comments and headers. Test lock as above.
  - safe-rm.sh :1-4: case 7 fails another harness delete only while the harness rule stays (12.10). Otherwise it says that deletes through `safe_rm` are an authors' rule.
  - temp-safety.test.sh :1-4: drop "a group run.sh cannot stop keeps the root", and say what the cases now cover: the stop by KILL, the skip, the guard line, the mktemp shapes, the stub hand-off and the watcher's handshake. Leave :8 as it is (held).
  - Any comment in `tests/` that still names `stop_running`, a TERM before the KILL, a 10s bound, the EXIT trap or case 13.
  - Test: `git grep -nE 'stop_running|kill_child|[Cc]ase 13' -- tests/` finds nothing. Each `EXIT` or `10s` hit in run.sh, lib.sh, install-lib.sh, safe-rm.sh and temp-safety.test.sh is `one()`'s own trap or case 6's lines that #352 owns.
  - Correction (13.12): that list misses run.sh :28 and :40, comments saying a test's own EXIT trap cannot leak its dir and that run.sh has no EXIT trap, and temp-safety.test.sh :196 and :215, two of case 7's rule samples in its heredocs. Commit d8415ca's body names them. Since 13.2, run.sh's anchor also sets `trap : EXIT` (:116), with its comment at :100-103.
- [x] 12.12 README.md Contributing, the #347 paragraph, as design.md "README" says: the 19-signal list, "no process left in the file's own process group" with the #354 exception, the skip, only what case 7 checks, and `safe_rm` as an authors' rule. The "never set `TMPDIR`" sentence stays as it is (held).
  - Test: the paragraph names no `testFiles`, no "TERM, HUP or INT" and no 10s bound.
- [x] 12.13 Run `orca-lc test-affected`. Every file it runs passes; the harness files show `SKIP` lines and the run exits 0. Say so in the commit body.
- [x] 12.14 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground on the final HEAD; it passes.

## 13. PR #350 second review

Fixes from the second review of PR #350, each with the documents it makes true again.

- [x] 13.1 run.sh resolves each file's real path before the name check and counts a file whose real path `realpath` cannot give as a FAIL (`== <name>`, `  FAIL: realpath failed`), whatever its name, so a run without a working `realpath` exits 1 instead of passing with nothing run. design.md "The fork bomb" and proposal.md's run.sh list and skip requirement state that order. README's Contributing says the suite needs bash, git, jq and the common Unix tools, that run.sh also needs `realpath`, `od` and `/dev/urandom`, and that a run fails when `realpath` does. Test lock as above.
  - Test: no case covers this. The check is the container run `r2-indep`: lines `X-5` (a `realpath` that exits 1) and `X-5b` (no `realpath` on PATH) show a non-zero exit and `FAIL: realpath failed`.
- [x] 13.2 The anchor's test subshell starts with `trap : EXIT`, a no-op that stops bash's exec of the subshell's last command: on bash 5.2.15 a test file whose last line is `a; <external command>` was exec'd in place of the subshell, the marker line never ran and the file counted as a FAIL. run.sh's anchor comment (step 3) and design.md's anchor (step 3, its code and a bullet) say why. Test lock as above.
  - Test: no case covers this; no test file ends that way today. The check is the container run `r2-probe`: all 13 `PROBE` lines pass.
- [x] 13.3 The guard line sets `fails=1` before `return 1 2>/dev/null || exit 1`: under run.sh its `return 1` ended only the `.` of the test file with `fails` still 0, the marker was written and a failed guard passed. Now the anchor's `[ "$fails" = 0 ]` fails and no marker is written; run directly the file still exits 1, and sourced from an interactive shell it still returns, as orca-85 decided. lib.sh sets `fails=0` before the file is sourced and nothing after the guard resets it. All 31 `tests/*.test.sh` and case 7's pinned `guard_line` carry the new line together. design.md "The guard line" and its decision log, and proposal.md's guard requirement, state it, with a scenario for a guard that fails under run.sh. Test lock as above.
  - Test: case 7 fails a file whose guard line differs from the pinned one. The check is the container run `r2-indep`: line `X-7` shows `0/1` and exit 1; and `direct-run.sh`: every file exits 1 with `run via tests/run.sh`.
- [x] 13.4 `tests/install-lib.sh` carries the guard line under its header comment. Run directly it had no stop: `temp_dir` was undefined, `$_p` empty, and the `links_ok` probe wrote `/f` and `/l` as root. Every sourcer (install.test.sh and temp-safety's fixture) sources it after lib.sh with HOME still `$ORCA_TEST_TMP/home`, so the line holds there. Were it to fail there, `fails=1` would still fail the file that sourced it. Case 7 checks only `*.test.sh`, so it is unchanged. design.md "The guard line" and proposal.md's guard bullet and requirement say so, with a scenario for a direct run. Test lock as above.
  - Test: no case covers this. The check is the container run `r2-root` as root: `/f` absent, exit 1.
- [x] 13.5 temp-safety case 25 tests the anchor's leader check. It runs a copy of run.sh without its `set -m` and `set +m` lines, beside copies of lib.sh and safe-rm.sh, on a fixture that writes a marker, under `setsid -w`, so the only group the anchor's `kill -KILL 0` could reach is the copy's own. It asserts the `got no process group of its own; not run` line, no marker, and exit 1, never 137. Where `setsid` is absent the case prints a note line and runs nothing. The file's header comment and design.md (the anchor's step 1, "Cases", "Running the cases before their fixes", Risks and the decision log) say so. Test lock as above.
  - Test: case 25. The check is the container run `exp.sh <sha> mutate2 anchor-without-group-check`: it ends `0/1`.
- [x] 13.6 run.sh's comment on where the root goes no longer says nothing is ever deleted under a file that may still run. `wait %%` returns once the anchor is reaped, not once its group is empty, so an anchor that alone gets a KILL, or a signal it does not trap, from outside (the OOM killer, for one) leaves its test running while its dir goes. The comment, design.md (where the root goes, the user-visible claims, Risks "The anchor KILLed alone" and the decision log), proposal.md's Out of scope and README's Contributing name that exception. The gap stays open: a group probe right after `wait %%` finds a normal end's group still exiting, so closing it takes a poll and a kept pid, against the timer and no-pid rules.
  - Test: no case covers this. The container run `r2-merged`, line `X15`, shows the gap: the child sees its dir `GONE`.
- [x] 13.7 Case 6's nested run.sh, started under `set -m`, leads its own group, so a stop of the outer run.sh while temp-safety.test.sh runs leaves it, its anchor and the fixture's `sleep 47` running in the deleted root for up to 47 s. proposal.md's Out of scope and design.md Risks "Processes outside the group" name it beside `orca-lc gate`'s group and gate.test.sh's `setsid`, with #354 owning the class and #352 case 6's own fix, after this change merges. Risks no longer says `run_gate`'s trap forwards to its group under a stop: run.sh's stop is a KILL, so that trap never runs. No code changes.
  - Test: none; case 6 is unchanged. Observed after a TERM to the outer run.sh during temp-safety.test.sh: the nested run.sh, its anchor, three anchor subshells and `sleep 47` still ran in the deleted root, and ended on their own 47 s later.
- [x] 13.8 run.sh's signal comment and design.md "Signals" no longer call the 19 every catchable signal whose default ends a script: IO, PWR, STKFLT and the real-time signals are not trapped, end run.sh and keep the root, as proposal.md's Out of scope says. design.md Risks "The anchor KILLed alone" names a signal the anchor does not trap beside the KILL, as run.sh's comment does, and no longer says the guard stops the file at its next temp step: the guard line runs once, when the file is sourced, and only `temp_dir` stops it. Comments and text only. Test lock as above.
  - Test: none; no behaviour changes.
- [x] 13.9 run.sh's signal comment, design.md "Stopping a file" and "`set -m` portability", and proposal.md's run.sh list and stop requirement no longer say `%%` reaches the anchor's group only while the anchor is alive and is `no such job` once `wait %%` returns. They name two windows in which `%%` names the dead anchor's group id: from bash's reap of the anchor to the `wait %%` that reports it, which Risks already accepted, and, on bash 5.3.20 but not 5.2.15, from that wait to bash's next fork. Risks gains "A job kept after `wait %%`" for the second, accepted as the first is. Comments and text only. Test lock as above.
  - Test: none; no behaviour changes. `bash -c 'set -m; ( sleep 3 & exec sleep 0.2 ) & set +m; wait %% 2>/dev/null; kill -0 %% 2>/dev/null; echo kill0=$?'` prints `kill0=0` on bash 5.3.20, and `kill0=1` with `/bin/true` between the wait and the `kill`; on 5.2.15 the same probe gives `no such job`.
- [x] 13.10 lib.sh's `stop_file` comment and design.md "`stop_file <reason>`" no longer rest the KILL's reach on the anchor being alive. The group id cannot be handed out again while the group has a member, and a caller inside the group is one; `stop_file` assumes such a caller, and a process that left the group and calls `temp_dir` once the group is gone could KILL another group handed the id. No test does that. lib.sh's `wrap_at` comment and design.md "The stub writer" no longer say the marker lives only in the stub's process and what it execs: it is exported to every process the real tool starts, as Risks "The marker reaches the real tool's children" says. Comments and text only. Test lock as above.
  - Test: none; no behaviour changes.
- [x] 13.11 design.md's stale numbers: handoff.test.sh's `rm -rf "$nf"` is at :61 and :101, not :60 and :100; there are 42 `$(new_repo)` calls in 23 files outside temp-safety.test.sh, not 43; and the anchor gets the file's real path, `"$rp"`, not `"$f"`. The 43 in the decision log stays as that day's record. Text only.
  - Test: `git grep -n 'rm -rf "$nf"' -- tests/handoff.test.sh` shows :61 and :101; `grep -o '\$(new_repo' tests/*.test.sh | grep -vc temp-safety` prints 42.
- [x] 13.12 Correcting notes on what group 12 and the Done-when table recorded, each item's box left as it was: 12.9 and 12.10's mutation runs went through `tests/run.sh`, not `orca-lc test-affected`, and their records are one line per mutation in commits 9b3f003 and 421f889, not diffs and failing lines; 12.11's account of the `EXIT` hits misses run.sh's two EXIT comments and case 7's two rule samples; the Done-when row for run.sh's mktemp check and lib.sh's TMPDIR refusal names test 2.4, which is case 6, and no case reaches lib.sh's refusal. Text only.
  - Test: none.
