## 1. Detection

- [x] 1.1 `bin/orca-lc` `stack_tool`: under `auto`, select gh-stack only when a whitespace-delimited field of `gh extension list` equals `github/gh-stack` (design.md "Change"); update the comment above it.

## 2. Test

- [x] 2.1 `tests/stack.test.sh`: add the lookalike-extension case in design.md "Test" (`orca-lc test-lock on`, reason in commit body, `orca-lc test-lock off`).
- [x] 2.2 Confirm the new case fails before 1.1 and passes after it (via `orca-lc test-affected`, never a direct `bash tests/...`).

## 3. Docs

- [x] 3.1 `README.md` `stackTool` row: `auto` (gh-stack when `github/gh-stack` is installed).

## 4. Gate

- [x] 4.1 Run `orca-lc gate`; it passes. Tick "Verified on Linux" in the PR notes.
