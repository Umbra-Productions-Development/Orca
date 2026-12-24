## Context

One change for three docs bugs triaged together (#203, #160, #111). All three reproduce on origin/main as of 2026-12-02, except that #111's `docs/daily-use.md` half was already fixed by #110; its `orca` skill half remains.

## `discover list`

#203 step 1 needs a command that lists the discoveries directory with the code's defaults. Options weighed:

- `orca-lc triage`: lists only `none` and untagged files, so a discovery already enforced by a hook or skill, or a `reference` one, would be missed and recorded twice. Not enough for "check existing first".
- A shell expression in the skill re-stating the defaults (`<root>/.orca`, `discoveries`): duplicates `disc_dir` and drifts when a default changes.
- Making `orca-lc config` print defaults for unset keys: changes a command every hook and script reads, far past this ticket.
- **`orca-lc discover list`** (chosen): reuses `disc_dir`, so it always lists the folder `discover` writes to.

Behaviour:

- Lists `"$(disc_dir)"/*.md`, not `archive/`. Each row: `printf '%-9s %s%s\n' <enforced-by> <slug> <rule column>`, the rule column `  <rule>` (two spaces, then the rule) for a file with frontmatter and empty for one without — same column style as `triage` (`<enforced-by>` padded to the width `triage` uses for `none`/`untagged`), slug without `.md`. A file without frontmatter: `untagged` padded, then `<slug>`, no rule column; the same name form as tagged rows (`triage` keeps its own `<file name>` form).
- An empty or missing directory prints nothing and exits 0; `list` does not create the directory (unlike the create path, which `mkdir -p`s first — move that `mkdir -p` below the `list` branch or skip it for `list`).
- `list` takes no arguments; extra arguments are a usage error (exit 2) like other subcommands.
- `list` becomes a reserved word like `set` and `archive`: `orca-lc discover list "<rule>"` no longer creates a slug named `list`. Acceptable; no existing discovery uses it.

## Test

`tests/discover.test.sh`, in the existing `new_repo` repo, whose default config (`tests/lib.sh`) sets neither `sharedDir` nor `discoveriesDir`:

- `discover list` with no discoveries yet: empty output, status 0, and no discoveries directory created.
- After creating `some-rule` (none), `hooked` (hook), one `reference`, and the loose untagged file: each appears once with its enforced-by and rule; the untagged file shows as `untagged  loose`, without `.md`.
- After `discover archive` of one: it is no longer listed.
- `discover list extra`: status 2.

Test edits need the test lock: `orca-lc test-lock on`, reason in the commit body, `orca-lc test-lock off`.

## Docs wording

- discover skill step 1: ``Check existing discoveries first: `orca-lc discover list` prints each one's slug. If one covers it, update that file instead: `<slug>.md` in `<sharedDir>/<discoveriesDir>`, the two keys of `.orca/config.json`, each defaulting on its own: `sharedDir` to `.orca` at the repository root, `discoveriesDir` to `discoveries`.``
- discover skill step 3 gains: `` `reference` (a domain fact that needs no enforcement; it stays live and `triage` skips it) ``, placed before `none`.
- README Configuration: "`orca-lc init` writes the config, proposing each value from the repository, and a rerun edits it."
- orca skill Handoffs, after "`write` refuses while another session's is unconsumed;": "a session with no session id is refused even over its own; pass `--as <name>` to take over another session's handoff, or when this session has no session id." This replaces the old `--as` clause, so the two uses read as one rule.
- daily-use Discoveries: "a hook, a skill, a memory, `reference` (a fact that needs no enforcement), or nothing yet", and "`orca-lc discover list` lists them all; `orca-lc triage` lists the ones nothing enforces".

## Decisions

- Bundle #203, #160, #111 as one change and one PR — orchestrator handoff (triage).
- #203 step 1 uses a new `orca-lc discover list` rather than `triage`, a shell default expression, or defaults in `orca-lc config`; reasons in "`discover list`" above — decided by: user (delegated: recommended option).
- `discover list` shows live discoveries only, not `archive/`; step 1 is about rules still in force — decided by: user (delegated: recommended option).
- `discover list` output follows `triage`'s column style and adds the enforced-by value — decided by: user (delegated: recommended option).
- `discover list` prints the slug for every row, untagged included; `triage` keeps file names — decided by: orchestrator (review of orca-203, user asked for all fixes).
- A file with frontmatter but no `enforced-by:` value shows as `untagged` in `discover list` and `triage` alike, with its rule, rather than a blank first column or `none`: nothing records what enforces it, `discover archive` already lets it through as it does untagged files, and `triage` surfaces it instead of skipping it — decided by: apply (round-2 review of orca-203).
- `fm()`, the front-matter reader, trims whitespace around a value and reads `key:value` with no space, for every caller: handoff write, consume and tidy, `role start`'s ledger, and discoveries. The fields orca-lc writes read the same as before; a hand-edited field now reads the way it looks. Covered by a handoff test and a `role start` ledger test — decided by: orchestrator (round-4 review of orca-203).
- `fm_set` drops every frontmatter line `fm()` would read for the field, `key:value` with no space included, before writing `key: value`: otherwise a hand-written `sent-to:old` stayed above the new line and `fm()` read `old`. The `key:` prefix includes the colon, so a longer key such as `sent-to-x:` is never dropped. Covered by a `role start` resend test — decided by: orchestrator (round-9 review of orca-203).
- A hand-written `enforced-by: untagged` is a value like any other `discover set` refuses: `discover list` shows it as written and `triage` skips it, as `triage` on main did and as it skips every value other than a missing one or one starting `none`. `untagged` is only a label for a missing value, chosen where rows print, never a value the reader returns — decided by: apply (round-5 review of orca-203).
- `discover set` edits `enforced-by:` inside the frontmatter only: it rewrites the line there, adds one before the closing `---` when there is none, and refuses a file with no frontmatter or an unclosed one, with a message naming what to add. Main ran `sed -i` over the whole file, so a body line `enforced-by:` was rewritten and a file without the line was left untagged while `set` reported success — decided by: orchestrator (round-4 review of orca-203).
- One frontmatter boundary for `fm()`, the discovery readers and `discover set`: the lines after a line-1 `---` up to the first `---` after it, line 2 included, so `---` on lines 1 and 2 is an empty frontmatter that reads nothing from the body and that `set` inserts into — decided by: orchestrator (round-6 review of orca-203).
- `fm()` reads a field only when line 1 is `---`: main read from line 2 to the first `---` whatever line 1 was, so a file opening with a body line read a body line as a field. Every file orca-lc writes opens with `---`, so none reads differently — decided by: orchestrator (round-11 local review of orca-203).
- `fm_set` on a file whose line 1 is not `---` rewrites it unchanged: main inserted the field at the first `---` anywhere after line 1, body included. orca-lc calls it only on handoffs it wrote, which open with `---` — decided by: orchestrator (round-11 local review of orca-203).
- The `role start` rollback after a failed first prompt always finishes: it tries to clear `sent` and `sent-to`, removes the ledger file, and dies with the rerun message, even when a clear fails, since `fm_set` dies on a failed write and would otherwise exit with a ledger saying the handoff was sent. A failed clear prints its own error, and the message then names `--new` instead of a plain rerun, because a handoff still stamped `sent-to` reads as already sent — decided by: propose (round-11 local review of orca-203, follow-up of the `fm_set` failure change).
- `role start --new` with the same body skips the "already sent" check on the handoff's `sent-to` when the session has no ledger file, and resends the handoff (clearing an idle live session first, as `--new` does): the rollback removes the ledger file, so the `--new` rerun its message names sends the job instead of printing `already sent: <handoff>`. With a ledger file for the same body, `--new` still prints `already sent`. This changes the documented rerun rule, and the orca skill, README and daily-use say so — decided by: user (2026-12-24, gap found by apply while working the rollback Decision above).
- #160: reword "writes it" to "writes the config" rather than move the `.gitignore` sentence; smallest diff, both fixes were offered in the #159 review suggestion — decided by: user (delegated: recommended option).
- #111: docs only, in the orca skill; no change to how an id-less session is matched (daily-use already documents `--as`, from #110's review) — decided by: user (delegated: recommended option).
- `docs/daily-use.md` "Discoveries" also gains `reference`, found during exploration as the same omission as #203 — decided by: user (delegated: recommended option).
- No spec delta: no `openspec/specs` baseline until #62 — propose.
