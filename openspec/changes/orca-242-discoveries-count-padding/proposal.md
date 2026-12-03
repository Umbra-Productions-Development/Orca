## Why

`orca-lc context`, which the SessionStart hook prints, counts discoveries with `u=$(cmd_triage | wc -l)` (`bin/orca-lc`, `cmd_context`). BSD `wc -l` left-pads its count, so on macOS the line reads `discoveries awaiting enforcement:        3 (orca-lc triage)`. The `[ "$u" -gt 0 ]` test still works; only the printed line is wrong (issue #242).

## What Changes

- `cmd_context` trims the count arithmetically: `u=$(( $(cmd_triage | wc -l) ))`. The line then reads `discoveries awaiting enforcement: N (orca-lc triage)` on GNU and BSD alike.
- `tests/discover.test.sh` gains a case that puts a padding `wc` stub first on PATH for one `orca-lc context` call and asserts the exact line, so Linux runs catch the BSD shape.

## Impact

- Code: `bin/orca-lc` (one line in `cmd_context`). Tests: `tests/discover.test.sh` (new case, needs the test lock).
- Scope check: this is the only `wc` call in `bin/`, `hooks/`, `skills/`, `agents/` and `install.sh`; no other count in `orca-lc context` output goes through `wc`.
- No command, flag or config key changes; no spec delta (`openspec/specs` does not exist yet, #62).
