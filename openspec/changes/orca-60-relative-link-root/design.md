# Design: a relative or dangling link at an install target

## Context

Established facts (install.sh as #16 left it):

- `link_root <link> <rel>` sets `l=$(readlink "$1")`, `root=${l%/"$2"}`, and prints `root` when the strip changed `l` and `[ -f "$root/bin/orca-lc" ]`. A relative `l` makes `root` relative, so the `-f` test resolves against the current directory of the install.sh process, not the link's directory.
- `classify` calls `link_root` on every link target and compares the result with `$here` as a string: equal is `current`, anything else is `other` (the another-checkout stop without `--force`). No result is `kept`.
- `here_p` is `$here`'s physical path (`pwd -P`); `in_here` already compares against it.
- `link_root` has two more callers: the targets-no-longer-shipped pass in apply, and uninstall's `link` records. Both only ask whether the link is still Orca's.
- `classify` starts with `[ ! -e "$t" ]` → `absent`; the apply step removes a dangling link and places Orca's. #16's design table names this ("absent: nothing at target, or a dangling link").

Probe (scratch dir, link `home/.claude/skills/orca -> ../../../co/skills/orca`, `co/bin/orca-lc` present): `link_root` printed nothing from `/` and `../../../co` from the link's directory.

## Change

- `link_root`: after the strip, resolve `root` from the link's directory, `(cd "$(dirname "$1")" && cd "$root" && pwd -P)`; on failure (no such directory) print nothing and fail. An absolute `root` resolves the same way. Print the physical path when it holds `bin/orca-lc`.
- `classify`: compare `croot` with `$here_p` instead of `$here`. `croot` (and so the "belongs to the Orca checkout at <path>" message) is the resolved physical path.
- No change to the `current` apply branch: an existing relative link into this checkout is left in place and recorded `link <target> <source>`.
- No change for dangling links.

The callers at the no-longer-shipped pass and uninstall need no edit: they only test `link_root`'s status.

## Tests

In `tests/install-keep.test.sh`, inside the existing `links = 1` block (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

1. **Dangling third-party link.** `$sk/grilling -> $tmp/nonexistent/grilling`. Install exits 0, and `$sk/grilling` is Orca's (links to `$src/skills/grilling`).
2. **Relative link into this checkout.** `$sk/orca` as a relative link to `$src/skills/orca`, built from the link's directory. Install exits 0, prints no `kept $sk/orca` line, and the link is left byte-for-byte as it was (same `readlink`).
3. **Relative link into another Orca checkout.** `$sk/orca` as a relative link into `$tmp/other-orca/skills/orca`. Install exits 1 without `--force`, and the message names the other checkout's absolute physical path. Restore with `--force` afterwards, as the existing other-checkout case does.

install.sh runs from the test's own current directory, not the link's, so case 2 fails on today's code.

## Decisions

- A dangling link at a target stays `absent` and is replaced by Orca's link; only a test is added — user (grilling Q1, 2026-12-08).
- A relative link resolves from the link's own directory — user (grilling Q2).
- The checkout a link points into is compared with this checkout by physical path, and the another-checkout message prints the resolved absolute path — user (grilling Q3).
- The fix lives in `link_root`, so classify, the no-longer-shipped pass and uninstall all recognise relative links — user (grilling Q4).
- An existing relative link into this checkout is current: left as it is, not rewritten, recorded `link` — user (grilling Q5).
- `tests/install-keep.test.sh` covers the dangling third-party link, the relative link into this checkout, and the relative link into another checkout (still refused without `--force`) — user (grilling Q6).
