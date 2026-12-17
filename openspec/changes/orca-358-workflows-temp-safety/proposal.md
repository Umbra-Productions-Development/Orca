## Why

On main the test suite fails, so `orca-lc gate` fails on every branch rebased onto main and nothing can be pushed (issue #358; #325 for #302 waits on it). `tests/temp-safety.test.sh` case 7, added by #350 for #347, requires every `tests/*.test.sh` file to start with the guard line and to make temp dirs only through `temp_dir`. `tests/workflows.test.sh`, added by #284 just before #350 merged, does neither: its first line that is neither blank nor a comment is `shopt -s nullglob`, and line 202 runs `d=$(mktemp -d)`. Each PR was checked against a main without the other, and main's CI runs only the secrets scan.

## What Changes

- `tests/workflows.test.sh`: the guard line becomes its first line that is neither blank nor a comment, below the header comment (`:1-4`) and above `shopt -s nullglob`.
- `tests/workflows.test.sh:202`: `d=$(mktemp -d)` becomes `temp_dir d`, from `tests/lib.sh`.

Nothing else changes: no scan logic, fixture or assertion in the file, and no other file.

## Impact

- Files: `tests/workflows.test.sh` only. It is a test file, so apply opens the test lock for it.
- Behaviour: run through `tests/run.sh`, the file checks the same workflows the same way. Run any other way it now stops at the guard, and a failed `mktemp` stops it through `stop_file` instead of writing fixtures under an empty `$d`. No command, flag or config key changes; README, `orca.example.json` and `orca-lc help` are unaffected.
- Out of scope: running the test suite in main's CI, which would have caught this; that goes to the orchestrator as a follow-up.
