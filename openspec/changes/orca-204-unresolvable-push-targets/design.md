# Design: push targets the hook cannot read literally

## Context

Established facts (main at f652654):

- `hooks/pretool.sh:10`: `cd "${cwd:-.}" 2>/dev/null || exit 0`. A payload cwd that does not exist skips every check, for every tool.
- `absdir` (:55) returns `/x` as is, maps `~` and `~/x` to `$HOME`, and joins anything else to the base dir as text. There is no expansion and no existence check.
- The new reading: `git_targets`/`git_seg` (:391-424) carry `dir` across segments. A `cd` moves it (`cd -` leaves it unchanged), and `-C`, `--git-dir` and `--work-tree` go through `absdir`. Leading words matching `PFX` (:173: `NAME=value`, `env`, `command`, `exec`, `time`, `nohup`) are skipped, so `GIT_DIR=x git push` is read as a plain `git push`.
- Main's reading: `main_targets`/`main_seg` (:435-496) is a verbatim copy of origin/main's, and it uses the same `absdir`. Push detection is the union of both readings (PR #144).
- `gate_push` (:458) skips a target whose `orca_root` is empty and blocks on the first stale one.
- `tokenize` (:174) records no subshell or group depth: `(` and `)` end a segment, and `{` is read as a command word.
- The reproductions in proposal.md all get rc=0 on a stale gate where a plain `git push` gets rc=2. Run as the hook is, with a Bash payload, in the ORCA-204 worktree.
- `git -C`, `--git-dir` and `--work-tree` go through `chdir()`/`realpath`, so git reads `..` physically. bash's `cd` reads `..` logically unless `-P` is given.

## Change

### `read_target` (new, beside `absdir`; used only by the new reading)

`read_target <kind> <arg>`, where kind is `cd`, `C`, `gitdir` or `worktree`. It reads the caller's current dir state and sets either `RT_DIR` (resolved) or `RT_UNRES=<arg>` (unresolvable). It is the one place that reads a target. ORCA-230 adds the Windows forms (`C:\`, `C:/`, `\\host`, backslashes) inside it later.

In order:
1. **`cd` options**: the caller passes the words after `cd`. `-L`, `-P`, `-e`, `-@` (combined too, e.g. `-LP`, last of L/P wins) and `--` are skipped. A bare `-` is `cd -`, which is unresolvable. Any other word starting with `-` is unresolvable: bash's cd fails, and the push runs in the current dir, which is already a candidate. No operand means `~`.
2. **Expansion without eval**:
   - `$PWD`, `${PWD}` and `~+` (and `~+/…`) expand to the reading's current logical dir, or to a `PWD=` value set after the last cd (see Tracked values).
   - `$HOME`, `${HOME}`, `~` and `~/…` expand to the hook's `$HOME`, or to a tracked `HOME=` value.
3. **Unresolvable**: the target is unresolvable when, after step 2, any of these holds:
   - it still holds `$` or a backtick
   - it holds `*`, `?`, `[` or `{`
   - it starts with `~` in any other form (`~user`, `~-`, `~N`, `~+N`, `~-N`)
   - kind is `cd`, the path is relative and does not start with `./`, `../` or `.`, and CDPATH is set, either in the hook's environment or by a `CDPATH=`/`export CDPATH=` earlier in the command
4. **Joining**: a relative path is joined to the current dir.
   - For `cd` without `-P`, `..` is collapsed logically with `textpath`.
   - For `cd -P`, `-C`, `gitdir` and `worktree`, the path goes through `abspath`, which is physical.
5. **Existence**: a `cd` or `-C` target that does not exist at hook time is unresolvable, whatever the separator (`;`, `&&`, `||`). A `--git-dir`/`--work-tree` target keeps today's reading when it is literal, and is unresolvable when it is not.

### Tracked values in the new reading

- **`HOME=` / `PWD=`**: a plain literal assignment as its own statement (`HOME=/x;`, `export HOME=/x;`) sets the value for later words. The target is unresolvable when:
  - the value holds `$` or a backtick
  - the assignment is a prefix (`HOME=/x cd "$HOME"`: bash expands the old value). A bare `HOME=/x cd` goes to `/x`.
  - the assignment is inside a subshell, a group, or a `bash -c` level other than the one being read (see Open questions, round 2)
  
  A `cd` resets the tracked `PWD` to the new dir, as bash does.
- **`CDPATH=`**: set by a `CDPATH=`/`export CDPATH=` statement earlier in the command. It makes a later relative `cd` unresolvable (rule 3).
- **`GIT_DIR=` / `GIT_WORK_TREE=`**: read like `--git-dir`/`--work-tree`, literal or unresolvable through `read_target`:
  - as a `NAME=value` prefix of the `git` word (`PFX` still skips the word, but its value is read first)
  - set earlier in the command (`GIT_DIR=x;`, `export GIT_DIR=x;`)
  
  A `--git-dir`/`--work-tree` option on the git command wins over the variable, as in git.

### Candidates and output

- `git_seg` keeps a *resolved dir* and a *candidate set*.
- A resolvable target moves the resolved dir, as today.
- An unresolvable target leaves the resolved dir unchanged: the last one that resolved, starting at the payload cwd. It adds the candidates {that dir, the payload cwd} and carries the unresolved argument text into later segments.
- A `git <verb>` then prints `"<verb> <dir>"` for its target, as today. When the target or an earlier cd was unresolvable, it prints a line for each candidate instead, marked with the unresolved argument. The exact shape is left to apply, as long as it survives the `awk '!x[$0]++'` dedupe and `gate_push`'s read.
- Commit targets get the same lines, which only feed the "report this commit" advice.

### `gate_push`

- A resolved `push <dir>` line blocks as today, with the same message.
- For unresolvable lines, it collects every candidate whose Orca repo is stale and blocks once with:

```
git push blocked: cannot resolve '<arg>'; judged against these dirs, whose gate marker is missing or stale:
<dir 1>
…
<dir 10>
+ <N-10> dirs
Run 'orca-lc gate' there, or name the directory literally. If this block was unexpected, record it: /discover
```

- At most 10 dirs are listed, one per line. The `+ <N-10> dirs` line appears only past 10.

### Missing payload cwd

- For Bash, the hook does not exit when `cd "$cwd"` fails. `cwd` keeps the text given, and `root` is set empty explicitly, not from `orca_root .`, because the hook's own cwd is then wherever it was started.
- Absolute targets are judged.
- A relative target from the missing cwd is unresolvable with no existing candidate, so it is allowed: git itself fails in a cwd that does not exist.
- Every other tool keeps `exit 0`.

### Unchanged

`absdir`, `main_seg`, `main_targets` and `main_union` stay byte-for-byte as on main. So does the `gate_push` call over `main_union push` that runs first. Everything main refuses is still refused.

## Tests

`tests/hook-push.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`).

**Refused (rc=2) from the stale checkout:**
- the issue's four: `cd "$(git rev-parse --show-toplevel)" && git push`, `git -C "$PWD" push`, `git -C "$(pwd)" push`, `cd $PWD && git push`, `R=.; git -C "$R" push`, `cd nonexistent-dir; git push`
- ``cd `pwd` && git push``, `cd "${PWD}" && git push`, `cd ~nobody && git push`
- `git --git-dir="$PWD/.git" push`, `git --work-tree="$X" push`
- `GIT_DIR="$X" git push`, `export GIT_DIR="$X"; git push`, and the same two with `GIT_WORK_TREE`
- `cd ~- && git push`, `cd ~1 && git push`
- `CDPATH=/tmp; cd p && git push`, and a relative cd with CDPATH set in the hook's environment
- `HOME=<stale>; cd "$HOME" && git push`, from a non-Orca cwd
- `HOME=/tmp cd "$HOME" && git push` (prefix form: unresolvable)
- `cd -P <stale> && git push` from a non-Orca cwd, and `cd -x . && git push` (unknown option)
- `link/..` under `-L` and `-P`, where the logical and physical parents are different repos and only the one bash would enter is stale
- `git -C <stale abs> push` with a payload cwd that does not exist
- more than 10 stale candidates: the message lists 10 dirs and `+ N dirs`

**Allowed (rc=0):**
- from the plain repo's cwd: `cd "$X" && git push` and `git -C "$(pwd)" push`
- from the stale cwd: `cd <abs plain> && git push`
- `cd "$HOME/<plain under HOME>" && git push`, with `$HOME` expanded

The cases for round 2's answers are added once those answers land.

## Decisions

- Which targets are unresolvable: `$` or a backtick, a glob or brace char, `~user`, `cd -`, a literal path that does not exist at hook time. Plus:
  - (A) `GIT_DIR=`/`GIT_WORK_TREE=` as a prefix or an earlier or exported statement, read like `--git-dir`/`--work-tree`
  - (B) `~+` expands like `$PWD`; `~-`, `~N`, `~+N`, `~-N` are unresolvable
  - (C) a relative cd is unresolvable under CDPATH, set in the env or in the command
  
  Wrappers the hook does not see as git (D) are a follow-up, not this change — decided by: user (round 1, Q1).
- An unresolvable target is judged against every candidate: the last resolved dir before it (starting at the payload cwd) and the payload cwd. The push is refused if any is a stale Orca repo — decided by: user (round 1, Q2).
- `$PWD`, `${PWD}`, `$HOME`, `${HOME}` (and `~+`) are expanded without eval, then judged as literal; any other `$` goes to the candidate rule. A `HOME=`/`PWD=` set earlier in the command is used where bash would use it (a plain literal statement, exported or not). It is unresolvable where bash would not use it or the hook cannot know it: a value with `$` or a backtick, a prefix assignment, or an assignment in a subshell, group or other `bash -c` level — decided by: user (round 1, Q3).
- A literal dir that does not exist at hook time goes to the candidate rule whatever the separator (`;`, `&&`, `||`) — decided by: user (round 1, Q4).
- For Bash, a missing payload cwd no longer exits the hook: absolute targets are judged, and relative ones go to the candidate rule with no existing candidate (allowed). Edit/Write with a missing cwd is a follow-up — decided by: user (round 1, Q5).
- Only the new reading changes: `git_seg` gets a helper returning one or more dirs per target, and `main_seg`/`main_targets` stay verbatim. The helper serves push and commit; commit only feeds the report-this-commit advice — decided by: user (round 1, Q6).
- One path reader: `absdir` stays exactly as on main, and both readings keep using it, with no `main_absdir` copy. `read_target` beside it, used only by the new reading, is the single place that reads a cd/-C/--git-dir/--work-tree target: resolution, `$PWD`/`$HOME` expansion, tilde forms and CDPATH. ORCA-230 adds the Windows forms inside it — decided by: user (round 1, Q7, changed from the recommendation).
- `cd` skips `-L`, `-P`, `-e`, `-@` and `--` and reads the real operand; any other word after `cd` starting with `-` (not a bare `-`) is unresolvable. `..` is read the way bash does: logically by default and with `-L`, physically with `-P` — decided by: user (round 1, Q8, changed from the recommendation).
- The block message names the unresolvable argument and lists every stale candidate dir, up to 10, one per line, then `+ <N-10> dirs`. It keeps both ways out: run `orca-lc gate` there, or name the directory literally — decided by: user (round 1, Q9, changed from the recommendation).
- Out of this change: `pushd` and wrappers (one follow-up), general assignment tracking (`R=/abs` is unresolvable; only HOME/PWD are tracked), and Edit/Write with a missing cwd (a second follow-up). Both follow-ups are reported to orca-session, not filed by propose — decided by: user (round 1, Q10).
- Tests: refused cases for every form found and for the additions, plus the allowed cases listed in Tests — decided by: user (round 1, Q11).

## Open questions (round 2, sent 2027-01-01)

Q12-16 in `.orca/grilling/orca-204-round2.md` are waiting for the user's answers: a `cd` in a subshell, pipeline, background, or after `||`, which is also fail-open on main; `{ … }` groups; and per-segment depth in `tokenize`, which Q3's subshell rule needs too. Apply does not start until they are folded in.

## Risks

- More refusals: a push from a stale Orca cwd whose target the hook cannot read is refused even when that target is a plain repo. The message names both ways out.
- The candidate set cannot name a *different* Orca repo behind `$X`; #68 (the pre-push hook) covers that.
- `read_target` runs per target per segment. It adds no subprocess beyond the existing `orca_root` and `abspath` calls, and a `cd -P`, a test for an existing dir, per target.
