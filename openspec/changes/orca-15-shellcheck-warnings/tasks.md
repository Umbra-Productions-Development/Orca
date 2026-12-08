## 1. Fix the warnings

- [x] 1.1 `bin/orca-lc`: rename `role start`'s `old` to `old_ag`; quote `--until "done"` at `:981` and `:1021`.
- [x] 1.2 `hooks/pretool.sh`: `mask`'s `hd` → `mhd`, the top-level `r` → `crole`, `scan`'s `r` → `why`; SC2088 directives at `:52` and `:625`; `[\(\{]` at `:239`; quoted `'write'`/`'search'` at `:605` (design.md "Per-site changes").
- [x] 1.3 `install.sh:241`: `tail=''`.
- [x] 1.4 `shellcheck -S warning bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh` prints nothing and exits 0.

## 2. Gate

- [ ] 2.1 `.orca/config.json` `gate`: `-S error` becomes `-S warning`; the file list is unchanged.
- [ ] 2.2 `orca-lc gate` passes.
