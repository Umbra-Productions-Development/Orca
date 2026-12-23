## 1. Tests first

- [x] 1.1 `orca-lc test-lock on`; add the four link-mode cases of design.md "Tests" to `tests/install-keep.test.sh`; reason in the commit body; `orca-lc test-lock off`. Case 2 (and case 3's absolute path) fail on the current `install.sh`; case 1 passes; case 4 fails with a logical `cd` in `link_root`.

## 2. Fix

- [x] 2.1 `link_root`: resolve the stripped root from the link's directory to a physical path, per design.md "Change".
- [x] 2.2 `classify`: compare `croot` with `$here_p`.
- [x] 2.3 `tests/run.sh tests/install-keep.test.sh` passes with the link cases running (no SKIP line); `tests/install.test.sh` and `tests/install-config-dir.test.sh` still pass.

## 3. Verify

- [x] 3.1 Run `orca-lc gate`; it passes.

## 4. Review round (Excalimbito, PR #333)

- [x] 4.1 `orca-lc test-lock on`; add cases 5, 6 and 7 of design.md "Tests" to `tests/install-keep.test.sh`, following main's temp-safety rules (#350); reason in the commit body; `orca-lc test-lock off`. Cases 5 and 6 fail on the current `install.sh`.
- [x] 4.2 `classify`: compare `$(norm "$m_checkout")` with `$here_p` in the manifest check (comment 5033105967).
- [ ] 4.3 `link_root`: drop trailing slashes from `l` before the strip (comment 5033105974).
- [ ] 4.4 `tests/run.sh tests/install-keep.test.sh` passes with the link cases running; `tests/install.test.sh` and `tests/install-config-dir.test.sh` still pass.
- [ ] 4.5 Run `orca-lc gate`; it passes.
