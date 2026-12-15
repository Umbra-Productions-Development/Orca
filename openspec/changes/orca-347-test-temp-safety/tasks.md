Binding constraints, verbatim from the ORCA-347 handoff:

- "The regression tests must not be able to reach a real `rm` if they regress. A stub `rm` goes first on PATH and records its arguments, as the issue says. Review checks this."
- "Any experiment that reproduces the empty-`$d` path runs only with a stub `rm` or against a throwaway directory, never against a real HOME."
- "Never run `tests/install.test.sh` ad hoc with a hand-set TMPDIR or ORCA_TEST_TMP. Run tests only through orca-lc (gate / test-affected). Never stop, time out or background a running gate or `tests/run.sh`."

Every task in groups 1–6 edits files under `tests/`. Each one is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`. Groups 9 and 10 have their own heads below.

Where each Done-when item of issue #347 is covered:

| Done when | Tasks |
|---|---|
| `sandbox()` aborts on a failed, empty or non-directory `mktemp -d`, as a failure of the file, distinct from SKIP | 5.1 (test: 2.2) |
| The HOME and `CLAUDE_CONFIG_DIR` guards reject an empty `$d` and end the case | 5.1, 5.2 |
| No bare `rm -rf "$HOME"`; the 15 sites go through one checked helper | 5.3, then 9.9: the helper deletes nothing, and the harness deletes only through `safe_rm` (tests: 2.5, then 9.4's cases 7, 9 and 10) |
| `run.sh` checks its own `mktemp -d` and ends the running file on TERM, HUP and INT before removing `$root`; `lib.sh` refuses to start without an existing `$TMPDIR` | 3.1–3.4, 4.1 (test: 2.4), then 10.3: the stop gives up 10s after the KILL and keeps `$root` (test: 10.1 case 13) |
| The other unchecked `$(mktemp …)` calls go through one `lib.sh` helper that exits on failure | 4.2, 4.3, 5.4, 6.1 (test: 2.5) |
| Regression tests for the unusable-TMPDIR sandbox and the TERM-ended runner, unable to reach a real `rm` | 2.1–2.4, 2.6 |
| README or docs say the suite deletes and recreates its sandbox HOME, and what protects the real one | 7.1, then 9.10: since 2026-12-14 the suite never deletes a HOME, and the README says so |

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

Follow-up outside the diff, for the orchestrator: set `"testFiles": "\\.test\\.sh$"` in Orca's own `.orca/config.json`. It is untracked (the shared dir), so apply does not touch it.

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
- [ ] 11.7 Run `env -u ORCA_TICKET -u ORCA_ROLE orca-lc gate` in the foreground on the final HEAD; it passes.
