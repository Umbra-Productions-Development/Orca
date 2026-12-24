## Why

Three docs disagree with what `orca-lc` does today (checked on origin/main, 2026-12-02):

- **#203** — `skills/discover/SKILL.md` step 3 offers `hook|skill|memory|none` and never `reference`, which `cmd_discover` accepts and the orca skill's Discoveries section describes; a domain fact recorded through the skill gets `none` and sits in `orca-lc triage` forever. Step 1 runs `ls "$(orca-lc config sharedDir)/$(orca-lc config discoveriesDir)"`; `orca-lc config` prints nothing for an unset key (`cmd_config` passes no default), while `disc_dir` defaults to `<root>/.orca` and `discoveries`, so with neither key set the command lists `/`. `docs/daily-use.md` "Discoveries" lists the same four places and omits `reference` too.
- **#160** — README "Configuration": "`orca-lc init` writes it" follows the `.gitignore` sentence added by #159, so "it" reads as the `.gitignore` line instead of `.orca/config.json`.
- **#111** — a session with no session id is refused by `handoff write` even when the live handoff is its own, and must pass `--as` (`bin/orca-lc`, the `no session id here, pass --as <name>` die). `docs/daily-use.md` already says so (added by #110); the `orca` skill's Handoffs section still does not.

## What Changes

- New `orca-lc discover list`: prints every live discovery in the discoveries directory, defaults applied, one per line as `printf '%-9s %s%s\n'` of `<enforced-by> <slug> <rule column>`, the enforced-by column padded as `triage` pads it; the rule column is `  <rule>` (two spaces, then the rule) for a file with frontmatter and empty for one without, so a file without frontmatter prints `untagged` padded, then `<slug>`. Archived ones are not listed.
- `orca-lc triage` reads discoveries through the same reader, frontmatter only: besides what it lists today, it lists a file with frontmatter but no `enforced-by:` value, a file whose `---` is never closed, and one with an empty frontmatter as `untagged`, and no longer reads an `enforced-by: none` that appears only in the body, so the SessionStart "discoveries awaiting enforcement" count can rise or drop: it now counts those untagged files, and no longer counts a file whose frontmatter names an enforcer and whose body has `enforced-by: none`, which main counted (design.md Decisions).
- `orca-lc discover archive` reads `enforced-by:` through the same frontmatter-only reader: it refuses a frontmatter value starting `none` as before, and archives a file with no value there, as it already archived untagged files, so a file whose only `enforced-by: none` is a body line, which main refused, is now archived while `triage` lists it as `untagged` (design.md Decisions).
- `orca-lc discover set` edits `enforced-by:` inside the frontmatter only, adds the line before the closing `---` when the frontmatter has none, and refuses a file with no frontmatter or an unclosed one; main ran `sed -i` over the whole file, body lines included (design.md Decisions).
- The shared front-matter reader `fm()` trims whitespace around a value and reads `key:value` with no space; `fm_set` drops every frontmatter line `fm()` would read for the field, the no-space form included, so a rewritten hand-edited field reads its new value. Both need `---` on line 1: `fm()` reads nothing from a file opening otherwise (main read from line 2 whatever line 1 was), and `fm_set` leaves such a file unchanged (main inserted at the first `---`, body included) (design.md Decisions).
- `orca-lc role start`: when the first prompt fails, the rollback removes the ledger file and prints the rerun message even when clearing `sent`/`sent-to` fails, and names `--new` when it does; `--new` with the same body resends when the session has no ledger file, instead of printing `already sent` from the handoff's `sent-to` stamp, so that rerun sends the job. The orca skill, README and `docs/daily-use.md` state the new rerun rule (design.md Decisions).
- `skills/discover/SKILL.md`: step 1 uses `orca-lc discover list`; step 3 adds `reference` (a domain fact that needs no enforcement; it stays live and out of `triage`).
- `docs/daily-use.md` "Discoveries": adds `reference` to where a discovery is enforced, and names `orca-lc discover list`.
- `orca-lc help`: add `discover list` (README lists no discover subcommands).
- README "Configuration": "`orca-lc init` writes it" becomes "`orca-lc init` writes the config".
- `skills/orca/SKILL.md` "Handoffs": a session with no session id is refused even over its own live handoff and passes `--as <name>`.
- `tests/discover.test.sh`: cases for `discover list` with neither `sharedDir` nor `discoveriesDir` set.

## Impact

- Code: `bin/orca-lc` (`cmd_discover` gains a `list` branch; `cmd_triage` shares its frontmatter-only reader, also lists as untagged a frontmatter file with no `enforced-by:` value, an unclosed frontmatter and an empty one, and no longer reads a body-only `enforced-by: none`; help line; the shared front-matter reader `fm()` trims whitespace and reads `key:value`, which handoff and `role start` ledger reads use too, and `fm_set` replaces a field in either form). `discover set` edits the frontmatter only. Tests: `tests/discover.test.sh`, `tests/handoff.test.sh`, `tests/role-sessions.test.sh` (need the test lock).
- Docs: `skills/discover/SKILL.md`, `skills/orca/SKILL.md`, `docs/daily-use.md`, `README.md`.
- One new subcommand, no config key or flag changes. No spec delta (`openspec/specs` does not exist yet, #62).
- Closes #203, #160, #111 in one PR.
