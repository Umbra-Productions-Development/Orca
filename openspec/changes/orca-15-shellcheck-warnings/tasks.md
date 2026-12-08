## 1. Fix the warnings

- [x] 1.1 `bin/orca-lc`: rename `role start`'s `old` to `old_ag`; quote `--until "done"` at `:981` and `:1021`.
- [x] 1.2 `hooks/pretool.sh`: `mask`'s `hd` → `mhd`, the top-level `r` → `crole`, `scan`'s `r` → `why`; SC2088 directives at `:52` and `:625`; `[\(\{]` at `:239`; quoted `'write'`/`'search'` at `:605` (design.md "Per-site changes").
- [x] 1.3 `install.sh:241`: `tail=''`.
- [x] 1.4 `shellcheck -S warning bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh` prints nothing and exits 0.

## 2. Gate script

- [ ] 2.1 Add `scripts/gate.sh` as in design.md "The gate script" (mode 100755): today's gate checks, shellcheck at `-S warning`, `scripts/*.sh` in the file list. Do not edit `.orca/config.json`: the orchestrator does that (design.md "Transition").
- [ ] 2.2 `bash scripts/gate.sh` passes from the worktree root. Then, once the orchestrator reports the shared config edited, `orca-lc gate` passes.
