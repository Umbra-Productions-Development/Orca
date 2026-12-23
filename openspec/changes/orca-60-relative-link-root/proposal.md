## Why

Issue #60 (found in the ORCA-28 review, PR #57) reports two install targets that `install.sh` misreads as another Orca checkout:

- **A dangling link at a target.** Since #16, `classify` (`install.sh`) treats a dangling link as `absent`, removes it and places Orca's link. The install no longer refuses, but no test covers the case.
- **A relative link into this checkout.** `link_root` strips the source's repo-relative path from `readlink`'s raw output and tests `[ -f "$root/bin/orca-lc" ]`. When the link is relative, that test runs against the directory install.sh was started from, not the link's own directory. Run from anywhere else, the test fails and the link is classed `kept`, with `kept <target>, which Orca did not install` printed, and Orca's link is never placed. When the test happens to pass, the relative `root` never equals `$here`, so the target is classed `other` and the install refuses with "belongs to the Orca checkout at <relative path>". A link that reaches this checkout through another spelling (a symlinked parent, a `..`) fails the same string comparison.

## What Changes

- `link_root` resolves the link's target from the link's own directory and prints the checkout's physical path (`pwd -P`), or nothing when the target holds no `bin/orca-lc`.
- `classify` compares that path with this checkout's physical path (`here_p`), so a relative link, or a link through another spelling, into this checkout is "ours, current". It stays as it is (not rewritten) and is recorded `link`.
- The "belongs to the Orca checkout at <path>" message names the resolved absolute path.
- The other two callers of `link_root` (removing targets no longer shipped, and uninstall's `link` records) recognise relative links the same way, through the same function.
- `classify`'s check against the manifest's recorded checkout compares physical paths too, so a manifest that names this checkout under another spelling (a symlinked checkout path) no longer turns a current target into `other` or names this checkout as the other one.
- `link_root` drops trailing slashes from the link's text first, so `../../co/skills/orca/` is read like `../../co/skills/orca`.
- A dangling link stays `absent`: it is replaced by Orca's link (no code change; test added).
- `tests/install-keep.test.sh` gains seven link-mode cases: a dangling third-party link, a relative link into this checkout, a relative link into another Orca checkout, a relative link under a symlinked config dir, a rerun through another spelling of this checkout, a link whose text ends in a slash, and `--uninstall` removing a relative link into this checkout.

## Impact

- Code: `install.sh` (`link_root`, `classify` and its manifest check). No flag, message format or manifest record changes; README and `orca-lc help` are unaffected.
- Tests: `tests/install-keep.test.sh` (test edit under `orca-lc test-lock`).
- Out of scope: following a chain of links (a link to a link into a checkout); `link_root` still reads one hop, as #57 did.
