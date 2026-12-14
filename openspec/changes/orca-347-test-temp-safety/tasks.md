Binding constraints, verbatim from the ORCA-347 handoff:

- "The regression tests must not be able to reach a real `rm` if they regress. A stub `rm` goes first on PATH and records its arguments, as the issue says. Review checks this."
- "Any experiment that reproduces the empty-`$d` path runs only with a stub `rm` or against a throwaway directory, never against a real HOME."
- "Never run `tests/install.test.sh` ad hoc with a hand-set TMPDIR or ORCA_TEST_TMP. Run tests only through orca-lc (gate / test-affected). Never stop, time out or background a running gate or `tests/run.sh`."

Every task in groups 1–6 edits files under `tests/`. Each one is done with `orca-lc test-lock on`, the reason in the commit body, then `orca-lc test-lock off`.

Where each Done-when item of issue #347 is covered:

| Done when | Tasks |
|---|---|
| `sandbox()` aborts on a failed, empty or non-directory `mktemp -d`, as a failure of the file, distinct from SKIP | 5.1 (test: 2.2) |
| The HOME and `CLAUDE_CONFIG_DIR` guards reject an empty `$d` and end the case | 5.1, 5.2 |
| No bare `rm -rf "$HOME"`; the 15 sites go through one checked helper | 5.3 (test: 2.5) |
| `run.sh` checks its own `mktemp -d` and ends the running file on TERM, HUP and INT before removing `$root`; `lib.sh` refuses to start without an existing `$TMPDIR` | 3.1–3.4, 4.1 (test: 2.4) |
| The other unchecked `$(mktemp …)` calls go through one `lib.sh` helper that exits on failure | 4.2, 4.3, 5.4, 6.1 (test: 2.5) |
| Regression tests for the unusable-TMPDIR sandbox and the TERM-ended runner, unable to reach a real `rm` | 2.1–2.4, 2.6 |
| README or docs say the suite deletes and recreates its sandbox HOME, and what protects the real one | 7.1 |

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
- [ ] 2.3 Case 5: a temp failure inside `$(new_repo)`, with `mktemp` printing a directory inside the test's TMPDIR but outside the fixture's root, never an empty one. Test lock as above.
- [ ] 2.4 Case 6: for TERM, HUP and INT, a nested run.sh started under `set -m` with its output to a file gets the signal at its pid only. Assert the exit status is 128+signal, the fixture shell and its background child are gone the moment run.sh has exited, the marker is absent, and the log is clean. KILL any recorded pid still alive on failure. Test lock as above.
- [ ] 2.5 Case 7: the tree check for `$(mktemp` and `rm -rf "$HOME"` in `tests/*.sh`, skipping its own file. Test lock as above.
- [ ] 2.6 Run `orca-lc test-affected`. Confirm cases 1–7 fail before groups 3–6 and that the stub logs show it, and say so in the commit body. This run reproduces the empty-`$d` path and is safe only through 2.1's stubs.

## 3. Runner (`tests/run.sh`)

- [ ] 3.1 Check `root=$(mktemp -d)`: non-empty and a directory, else `run.sh: mktemp -d failed` on stderr and exit 1, before the EXIT trap and before any file runs. Test lock as above.
- [ ] 3.2 Start each file as `run_gate` does: `set -m`, `</dev/null &`, `pid=$!`, `set +m`, then wait with stderr dropped (design.md "One process group per file"). Test lock as above.
- [ ] 3.3 Add the stop routine: TERM the group, poll up to 10s, KILL what is left, wait until the group is gone, clear `pid`. Trap TERM, HUP and INT: ignore repeats, run the stop routine if a file is running, exit 128+signal, and let the EXIT trap remove `$root` (design.md "Stopping a file"). Test lock as above.
- [ ] 3.4 Run the stop routine before `rm -rf "$root/$total"` whenever the file's group outlives its shell. Test lock as above.

## 4. `tests/lib.sh`

- [ ] 4.1 Refuse to start unless `$TMPDIR` is an existing directory: FAIL line, exit 1. Test lock as above.
- [ ] 4.2 Add `stop_file <reason>`: FAIL line on stderr, `kill -TERM -- "-$$"`, `exit 1`, builtins only (design.md "`stop_file <reason>`"). Test lock as above.
- [ ] 4.3 Add `temp_dir <var>`: accept only a non-empty directory under `"$ORCA_TEST_TMP"/`, assign with `printf -v`, keep locals under the `_temp_dir_` prefix, and call `stop_file` otherwise. `new_repo` uses it. Test lock as above.

## 5. `tests/install-lib.sh`

- [ ] 5.1 `sandbox`:
  - `temp_dir d`;
  - `stop_file` when the `mkdir`, the `git clone`, the `rm -rf` of the copied dirs or the `cp -R` fails;
  - the HOME check becomes `"$d"/?*` and stops the file;
  - the link-mode SKIP `return 1` stays as it is.

  Test lock as above.
- [ ] 5.2 `guard`: reject an empty `$d` and anything not under `"$d"/?*`, then `fail` and exit the case subshell non-zero. Test lock as above.
- [ ] 5.3 Add `reset_home` (design.md "`reset_home`") and replace the 15 `rm -rf "$HOME"` sites as its table shows. :653, :655 and :845 are unchanged. Test lock as above.
- [ ] 5.4 The `links_ok` probe uses `temp_dir _p`. Test lock as above.

## 6. Other `mktemp` sites

- [ ] 6.1 Route the 26 remaining sites in 13 test files through `temp_dir`, using the forms in design.md "Call sites". Test lock as above.
- [ ] 6.2 Run `orca-lc test-affected` and confirm cases 1–7 now pass. Say so in the commit bodies.

## 7. Docs

- [ ] 7.1 `README.md` Contributing: add the paragraph from design.md "README" after the "Run the tests…" line.

## 8. Gate

- [ ] 8.1 Run `orca-lc gate` in the foreground; it passes.
