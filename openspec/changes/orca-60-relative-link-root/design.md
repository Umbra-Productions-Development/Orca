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

- `link_root`: before the strip, drop trailing slashes from `l`, so a link written `../../co/skills/orca/` (as tab completion writes it) strips like `../../co/skills/orca`. After the strip, resolve `root` from the link's directory, `(CDPATH='' cd -P -- "$(dirname "$1")" && CDPATH='' cd -P -- "$root" && pwd -P)`; on failure (no such directory) print nothing and fail. An absolute `root` resolves the same way. Print the physical path when it holds `bin/orca-lc`.
  - `cd -P` on both cds takes `..` physically, as the kernel does: under a symlinked parent (`~/.claude -> dotfiles/claude`), a logical `cd` reads `..` against the spelled path and can land in a directory the link does not point into.
  - `CDPATH=''` on both cds: with an exported `CDPATH`, a relative operand can be searched along it, and `cd` then prints the directory it reached into the substitution, which corrupts `root`.
- `classify`: compare `croot` with `$here_p` instead of `$here`. `croot` (and so the "belongs to the Orca checkout at <path>" message) is the resolved physical path.
- `classify`'s manifest check (`current` or `stale` turned `other` when the manifest names another checkout) compares physically too: `[ "$(norm "$m_checkout")" != "$here_p" ]`, with the existing `norm`. A manifest that recorded this checkout under another spelling (installed through `~/alias -> ~/co`, rerun from `~/co`, or the reverse) no longer turns a current target into `other`, so a rerun through another spelling of this checkout is no longer refused as if this checkout were the other one.
- No change to the `current` apply branch: an existing relative link into this checkout is left in place and recorded `link <target> <source>`.
- No change for dangling links.
- Out of scope, and it predates this change: a link resolves into this checkout while the manifest records a genuinely different checkout. The manifest check turns the target `other`, but `croot=${croot:-$m_checkout}` keeps the link's root, this checkout's physical path, so the refusal still names this checkout as the other one. This change leaves that case as it is.

The callers at the no-longer-shipped pass and uninstall need no edit: they only test `link_root`'s status. Both delete, and with this change they remove relative links they used to leave in place; case 7 covers uninstall. The no-longer-shipped and legacy paths stay with follow-up #334.

## Tests

In `tests/install-keep.test.sh`, inside the existing `links = 1` block (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

1. **Dangling third-party link.** `$sk/grilling -> $tmp/nonexistent/grilling`. Install exits 0, and `$sk/grilling` is Orca's (links to `$src/skills/grilling`).
2. **Relative link into this checkout.** `$sk/orca` as a relative link to `$src/skills/orca`, built from the link's directory. Install exits 0, prints no `kept $sk/orca` line, and the link is left byte-for-byte as it was (same `readlink`).
3. **Relative link into another Orca checkout.** `$sk/orca` as a relative link into `$tmp/other-orca/skills/orca`. Install exits 1 without `--force`, and the message names the other checkout's absolute physical path. Restore with `--force` afterwards, as the existing other-checkout case does.
4. **Relative link under a symlinked config dir.** `~/.claude` is a link to a physical directory, and `$sk/orca` is `../../co/skills/orca`. Read physically, `../..` from the real `skills` directory reaches a `co` that links to this checkout; read as text from `~/.claude/skills`, it reaches `$HOME/co`, a decoy directory holding `bin/orca-lc`. Install exits 0, prints no `kept $sk/orca` line, and leaves the link as it was. Only a physical resolution passes.

5. **Rerun through another spelling of this checkout.** `$tmp/alias` is a link to `$src`. Install through `$tmp/alias/install.sh`, then rerun through `$src/install.sh`: exits 0, prints no `belongs to the Orca checkout` line, and the links are left as they were. Rerun once more through `$tmp/alias/install.sh` (the manifest now names `$src`): exits 0 the same way.
6. **Link text with a trailing slash.** `$sk/orca` as a relative link into `$src/skills/orca` written with a trailing `/`. Install exits 0, prints no `kept $sk/orca` line, and leaves the link as it was.
7. **Uninstall removes a relative link into this checkout.** With `$sk/orca` a relative link into `$src/skills/orca` and install run over it, `--uninstall` exits 0, `$sk/orca` no longer exists (neither as a link nor as a file), and `$src/skills/orca` is intact (its `SKILL.md` still there).

install.sh runs from the test's own current directory, not the link's, so case 2 fails on today's code. Case 4 fails with a logical `cd` in `link_root`. Case 5 fails with the text comparison of `$m_checkout`; case 6 fails without the trailing-slash trim. Every new case follows main's temp-safety rules (#350): the guard line, and temp dirs only through `temp_dir`.

## Decisions

- A dangling link at a target stays `absent` and is replaced by Orca's link; only a test is added — user (grilling Q1, 2026-12-08).
- A relative link resolves from the link's own directory — user (grilling Q2).
- The checkout a link points into is compared with this checkout by physical path, and the another-checkout message prints the resolved absolute path — user (grilling Q3).
- The fix lives in `link_root`, so classify, the no-longer-shipped pass and uninstall all recognise relative links — user (grilling Q4).
- An existing relative link into this checkout is current: left as it is, not rewritten, recorded `link` — user (grilling Q5).
- `tests/install-keep.test.sh` covers the dangling third-party link, the relative link into this checkout, the relative link into another checkout (still refused without `--force`) — user (grilling Q6) — and a relative link under a symlinked config dir — orchestrator, from the round-2 code review finding that no case told link-directory resolution from current-directory resolution.
- `link_root` resolves with `cd -P` on both cds, so `..` is taken physically under a symlinked parent — orchestrator, from the round-2 code review finding on the logical cd.
- `link_root` clears `CDPATH` on both cds — orchestrator, from the round-1 code review finding (second cd) and the round-3 code review suggestion (first cd).
- `classify`'s manifest check compares `$m_checkout` with this checkout by physical path (`norm`), and a test covers a rerun through another spelling of the checkout — orchestrator, from Excalimbito's PR #333 review, Should fix comment 5033105967 (the check turned a current link back into `other` and named this checkout as the other one).
- `link_root` drops trailing slashes from the link's text before the strip, with a test — orchestrator, from Excalimbito's PR #333 review, Suggestion comment 5033105974.
- A test covers `--uninstall` removing a relative link into this checkout and leaving the checkout's `skills/orca` intact; the no-longer-shipped and legacy paths stay with #334 — orchestrator, from Excalimbito's PR #333 review, Suggestion comment 5033105980.
