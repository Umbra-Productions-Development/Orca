# Design: push targets the hook cannot read literally

## Context

Established facts (main at f652654):

- `hooks/pretool.sh:10`: `cd "${cwd:-.}" 2>/dev/null || exit 0`. A payload cwd that does not exist skips every check, for every tool.
- `absdir` (:55) returns `/x` as is, maps `~` and `~/x` to `$HOME`, and joins anything else to the base dir as text. There is no expansion and no existence check.
- The new reading: `git_targets`/`git_seg` (:391-424) carry `dir` across segments. A `cd` moves it (`cd -` leaves it unchanged), and `-C`, `--git-dir` and `--work-tree` go through `absdir`. Leading words matching `PFX` (:173: `NAME=value`, `env`, `command`, `exec`, `time`, `nohup`) are skipped, so `GIT_DIR=x git push` is read as a plain `git push`.
- Main's reading: `main_targets`/`main_seg` (:435-496) is a verbatim copy of origin/main's, and it uses the same `absdir`. Push detection is the union of both readings (PR #144).
- `gate_push` (:458) skips a target whose `orca_root` is empty and blocks on the first stale one.
- `tokenize` (:174) records no subshell or group depth: `(` and `)` end a segment, and `{` is read as a command word. Both readings carry a cd past a `)`, a `|`, a single `&` and a `||`.
  - So from a stale Orca cwd, `(cd /tmp); git push`, `cd /tmp | true; git push`, `cd /tmp & git push`, `true || cd /tmp; git push`, `false && cd /tmp; git push` and `[ -d /nope ] && cd /tmp; git push` are all allowed (rc=0).
  - From a non-Orca cwd, `{ cd <orca>; }; git push` is allowed, because the cd is never read.
  - From a non-Orca cwd, main's carry-over does refuse `(cd <stale orca>); git push` (rc=2, measured by orca-session).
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
   - kind is `cd`, the path is relative, is not `.` or `..` and does not start with `./` or `../` (`.hidden` still searches CDPATH), and CDPATH is set, either in the hook's environment or by a `CDPATH=`/`export CDPATH=` earlier in the command
4. **Joining**: a relative path is joined to the current dir. When the current dir is not known for certain (an earlier target was unresolvable, or an earlier cd uncertain), a relative target, or one using `$PWD`/`~+`, is unresolvable: it keeps the earlier candidates and adds each of them joined with the target, where that dir exists (`cd "$X"; cd sub; git push`, `git -C "$X" -C sub push`).
   - For `cd` without `-P`, `..` is collapsed logically with `textpath`.
   - For `cd -P`, `-C`, `gitdir` and `worktree`, the path goes through `abspath`, which is physical.
5. **Existence**: a `cd` or `-C` target that does not exist at hook time is unresolvable, whatever the separator (`;`, `&&`, `||`). A `--git-dir`/`--work-tree` target keeps today's reading when it is literal, and is unresolvable when it is not.

### Tracked values in the new reading

- **`HOME=` / `PWD=`**: a plain literal assignment as its own statement (`HOME=/x;`, `export HOME=/x;`) sets the value for later words. The target is unresolvable when:
  - the value holds `$` or a backtick
  - the assignment is a prefix (`HOME=/x cd "$HOME"`: bash expands the old value). A bare `HOME=/x cd` goes to `/x`.
  - the assignment is inside a subshell, a group, or a `bash -c` level other than the one being read (the depth from "Whether a cd took effect")
  
  A `cd` resets the tracked `PWD` to the new dir, as bash does.
- **After `&&`**: a plain literal `HOME=`, `PWD=`, `CDPATH=`, `GIT_DIR=` or `GIT_WORK_TREE=` statement after `&&` is known for the rest of its `&&` chain, since bash reaches those words only if the statement ran. It is unknown once the chain ends, at `;`, a newline, `||`, a single `&` or the group's `}`. So `true && HOME=/x && cd "$HOME" && git push` is judged against `/x`, and in `true && HOME=/x; cd "$HOME" && git push` the target is unresolvable. A later statement that sets the same name again is not affected.
- **Inside a backgrounded list**: bash runs the whole list in one background shell, so a `HOME=`, `PWD=`, `CDPATH=`, `GIT_DIR=` or `GIT_WORK_TREE=` statement in it is read as it would be without the `&`: certain, or after `&&` known for the rest of its chain. The value stops at the end of the backgrounded list. So `(GIT_DIR=<stale>/.git; git push) &` is refused from a plain cwd, and `GIT_DIR=<stale>/.git & git push` stays allowed there.
- **`CDPATH=`**: set by a `CDPATH=`/`export CDPATH=` statement earlier in the command. It makes a later relative `cd` unresolvable (rule 3).
- **`GIT_DIR=` / `GIT_WORK_TREE=`**: read like `--git-dir`/`--work-tree`, literal or unresolvable through `read_target`:
  - as a `NAME=value` prefix of the `git` word (`PFX` still skips the word, but its value is read first)
  - set earlier in the command (`GIT_DIR=x;`, `export GIT_DIR=x;`)
  
  A `--git-dir`/`--work-tree` option on the git command wins over the variable, as in git.

### Candidates and output

- `git_seg` keeps a *resolved dir* and a *candidate set*.
- A resolvable target moves the resolved dir, as today. A certain cd to a resolvable absolute target also clears the candidate set and the carried argument, since a certain cd is judged against its target only (round 2, Q13): `cd "$X"; cd /tmp; git push` is judged against `/tmp` only. An uncertain cd never clears it; it adds its target.
- An unresolvable target leaves the resolved dir unchanged: the last one that resolved, starting at the payload cwd. It adds the candidates {that dir, the payload cwd} and carries the unresolved argument text into later segments.
- A `git <verb>` then prints `"<verb> <dir>"` for its target, as today. When the target or an earlier cd was unresolvable, it prints a line for each candidate instead, marked with every argument or cd that left the candidates. The exact shape is left to apply, as long as it survives the `awk '!x[$0]++'` dedupe and `gate_push`'s read.
- Commit targets get the same lines, which only feed the "report this commit" advice.

### `gate_push`

- A resolved `push <dir>` line blocks as today, with the same message.
- For candidate lines, left by an unresolvable target or an uncertain cd, it collects every candidate whose Orca repo is stale and blocks once. For an unresolvable target the message is:

```
git push blocked: cannot resolve '<arg>'; judged against these dirs, whose gate marker is missing or stale:
<dir 1>
…
<dir 10>
+ <N-10> dirs
Run 'orca-lc gate' there, or name the directory literally. If this block was unexpected, record it: /discover
```

- At most 10 dirs are listed, one per line. The `+ <N-10> dirs` line appears only past 10.
- A cd whose target resolved but that is uncertain is not called unresolvable. In place of `cannot resolve '<arg>'`, the first line names the cd by its operand, without its options (`false && cd -P /tmp; git push` names `cd /tmp`):
  - uncertain for any reason other than a backgrounded list: `'cd <dir>' may not have taken effect`
  - uncertain only because its list, or a group it is in, is backgrounded: `'cd <dir>' may not have taken effect: its list ends with a single '&', so it runs in the background`
- When the block lists entries of more than one form, they are joined with `; `, in the order unresolvable, uncertain, backgrounded. Every cause is named, not only the first one met; several of one form share its wording, as in `cannot resolve '<a>', '<b>'`.
- The last line gives the ways out for the forms listed:
  - only backgrounded cds: `Run 'orca-lc gate' there, or run the push without the '&'`
  - backgrounded cds and another form: `Run 'orca-lc gate' there, or name the directory literally, or run the push without the '&'`
  - no backgrounded cd: `Run 'orca-lc gate' there, or name the directory literally`

### Missing payload cwd

- For Bash, the hook does not exit when `cd "$cwd"` fails. `cwd` keeps the text given, and `root` is set empty explicitly, not from `orca_root .`, because the hook's own cwd is then wherever it was started.
- Absolute targets are judged.
- A relative target from the missing cwd is unresolvable with no existing candidate, so it is allowed: git itself fails in a cwd that does not exist.
- Every other tool keeps `exit 0`.

### Whether a cd took effect (new reading)

- **Operators in `tokenize`**: `tokenize` records, for each segment, the operators between the previous segment and this one, in order, in a new array (e.g. `S_O`) beside `S_P`. Only the new reading uses it.
  - The operators are `;`, `&&`, `||`, `|` (also for `|&`), `&`, `(` and `)`. `&&` and `||` are recorded as one operator each, although `tokenize` handles `&&` one character at a time.
  - A newline is recorded as `;` when no operator is pending or the last one is `)`. Otherwise it is dropped, since bash continues the line after `&&`, `||` and `|`.
  - `tokenize` emits no empty segment, so one entry can hold several operators: in `(cd /a); (git push)` the second segment's entry is `);(`. A depth number alone would read both segments as the same subshell.
  - From these the new reading gets the `( )` depth, the separator on each side of a segment, and which segment is first in its list (none before it, or `;`, `&` or `(`). A `)` with no open `(`, as in a `case` pattern, is ignored.
  - The array joins `_treset` and every `local S_W S_P S_R S_H S_HEAD` list (`raw_targets`, `git_seg`, `tool_seg`), so a `bash -c` level does not overwrite the outer one.
- **`{` and `}`**: `tokenize` leaves them in `S_W` as words, so `tool_scan`, `_cw` and the tool advice do not change. `git_seg` reads them: a leading `{` opens a group, and the word after it is the command word and first in its list. A segment whose first word is `}` closes the group. The group's own separators are the ones before its `{` and after its `}`.
- **Subshell**: a cd inside `( … )` moves the dir only until the matching `)`. After it, the resolved dir and the candidate set are exactly what they were before the `(`.
  - In the union, main's reading still carries that cd past the `)`, as it does on main. So `(cd <stale orca>); git push` from a non-Orca cwd stays refused by `main_union`.
- **Group**: a cd inside `{ … }` carries on after the `}`, as in bash, unless the group itself is piped or backgrounded. In that case it is uncertain: bash runs the group in a subshell, and `{ cd /tmp; } | true; git push` pushes from the dir before the group.
- **Uncertain cd**: later segments carry **both** dirs, the one before the cd and the one after it, as candidates. The candidate rule then refuses if any of them is a stale Orca repo. A cd is uncertain when:
  - it sits in a pipeline, fed by or feeding a `|`
  - its list, or a list around it at any nesting depth, ends with a single `&`, which backgrounds the whole list. This is one rule for bare lists, `{ … }` and `( … )`: a push inside such a list whose directory depends on that cd is also judged against the dir the list started from. It covers every later push, whether it comes after the `&` (`cd /plain && x & git push`) or inside the list itself (`cd /plain && git push &`, `x && cd /plain && git push &`, `{ cd /plain && git push; } &`, `(cd /plain && git push) &`, `( (cd /plain && git push) ) &`).
    - It also covers a command the gate reads inside `bash -c` or `sh -c`, at any depth: when the `bash -c` is backgrounded, or sits in a backgrounded list, its whole command is read as backgrounded (`bash -c 'cd /plain && git push' &`, `(bash -c 'cd /plain && git push') &`, `bash -c 'bash -c "cd /plain && git push"' &`). That holds when the `bash -c` follows `||` or sits in a pipeline too (`x || bash -c 'cd /plain && git push' &`, `bash -c 'cd /plain && git push' | cat &`, `{ x || bash -c 'cd /plain && git push'; } &`). Wrappers the gate does not read stay with #380.
    - The rule is about a cd. A push that names its repo with a literal absolute `-C` is judged against that repo only, in a backgrounded list too: `git -C /plain push &`, `(git -C /plain push) &` and `bash -c 'git -C /plain push' &` are allowed from a stale cwd, and `git -C <stale> push &` is refused from a plain one. Such a `-C` also drops the candidates a cd before it left.
    - A `-C` that cannot be resolved (`git -C "$X" push &`) and a relative `-C` after a cd in the same backgrounded list (`cd /plain && git -C sub push &`), which stacks on that cd, stay judged against every candidate.
    - A literal absolute `--git-dir` is read the same way when no cd comes before it in the list (`git --git-dir=/plain/.git push &` is allowed). Unlike `-C`, it does not drop the candidates an uncertain cd left, so `cd /plain && git --git-dir=/plain/.git push &` is refused (see Risks).
    - Without the `&`, `(cd /plain && git push)` and `bash -c 'cd /plain && git push'` are judged against `/plain` only.
    - Refusing the push inside the list is deliberate. It is stricter than main, which allows it, and than bash, where that push would run in `/plain`. See Decisions, rounds 4 to 7.
  - it directly follows `||` (`true || cd /tmp && git push`)
  - it follows `&&` and the `&&` chain it is in has ended, at `;`, a newline or a `||` (`false && cd /tmp || git push` pushes from the dir before the cd). Inside the same `&&` chain the cd is certain, unless its list, or one around it, ends with a single `&`: `x && cd /a && git push` is judged against `/a` only. So is `a || b && cd /a && git push`: bash reaches that push only if the cd succeeded.
- **First command**: a cd that is the first command of its list is certain, unless that list is in one of the uncertain cases above (a pipeline, or a single `&` at its end or at the end of a list around it). So `cd /x && git push` and `cd /x; git push` are judged against `/x` only.
- **HOME/PWD assignments** (round 1, Q3) use the same structure: an assignment made in a subshell, group or `bash -c` level other than the one the target is read at is unresolvable.

### Unchanged

`absdir`, `main_seg`, `main_targets` and `main_union` stay byte-for-byte as on main. So does the `gate_push` call over `main_union push` that runs first. Everything main refuses is still refused.

## Tests

`tests/hook-push.test.sh` (test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`).

**Refused (rc=2) from the stale checkout:**
- the issue's four items (six commands): `cd "$(git rev-parse --show-toplevel)" && git push`, `git -C "$PWD" push`, `git -C "$(pwd)" push`, `cd $PWD && git push`, `R=.; git -C "$R" push`, `cd nonexistent-dir; git push`
- ``cd `pwd` && git push``, `cd "${PWD}" && git push`, `cd ~nobody && git push`
- `git --git-dir="$PWD/.git" push`, `git --work-tree="$X" push`
- `GIT_DIR="$X" git push`, `export GIT_DIR="$X"; git push`, and the same two with `GIT_WORK_TREE`
- `cd ~- && git push`, `cd ~1 && git push`
- `CDPATH=/tmp; cd p && git push`, and a relative cd with CDPATH set in the hook's environment
- `cd "$X"; cd sub; git push` and `git -C "$X" -C sub push`; the same from a plain cwd where only `<cwd>/sub` is a stale Orca repo
- `HOME=<stale>; cd "$HOME" && git push`, from a non-Orca cwd
- `HOME=/tmp cd "$HOME" && git push` (prefix form: unresolvable)
- `cd -P <stale> && git push` from a non-Orca cwd, and `cd -x . && git push` (unknown option)
- `link/..` under `-L` and `-P`, where the logical and physical parents are different repos and only the one bash would enter is stale. `cd link/..` with only the physical parent stale is refused too, by main's reading, so it is not an allowed case
- `true && HOME=<stale> && cd "$HOME" && git push` and `true && GIT_DIR=<stale>/.git && git push`, from a non-Orca cwd
- `true && HOME=<plain>; cd "$HOME" && git push` from the stale cwd (the chain has ended)
- `HOME=<plain> bash -c 'cd "$HOME" && git push'` from the stale cwd
- a value set inside a backgrounded list, from a non-Orca cwd: `(HOME=<stale>; cd "$HOME" && git push) &`, `(GIT_DIR=<stale>/.git; git push) &`, `export GIT_DIR=<stale>/.git && git push &`, `{ HOME=<stale>; cd "$HOME" && git push; } &`, `true && GIT_DIR=<stale>/.git && git push &`
- `git -C <stale abs> push` with a payload cwd that does not exist
- more than 10 stale candidates: the message lists 10 dirs and `+ N dirs`

**Allowed (rc=0):**
- from the plain repo's cwd: `cd "$X" && git push` and `git -C "$(pwd)" push`
- from the stale cwd: `cd <abs plain> && git push`
- `cd "$HOME/<plain under HOME>" && git push`, with `$HOME` expanded
- from the stale cwd: `true && HOME=<plain> && cd "$HOME" && git push`
- from the plain repo's cwd: `GIT_DIR=<stale>/.git & git push` (the value stops at the `&`)

**cd that may not have taken effect (round 2):**
- refused, from the stale cwd:
  - `(cd /tmp); git push`, `cd /tmp | true; git push`, `cd /tmp & git push`
  - `true || cd /tmp; git push`, `false && cd /tmp; git push`, `[ -d /nope ] && cd /tmp; git push`
  - `false || false && cd /tmp; git push`, `false && cd /tmp || git push`, `cd /tmp && true & git push`
  - `{ cd /tmp; } | true; git push`, `{ cd /tmp; } & git push`
  - `(cd /tmp); (git push)`
  - `true || cd /tmp && git push`
  - `true || cd /tmp; cd sub; git push`, where `<cwd>/sub` exists
  - `cd <plain> && git push &`, `x && cd <plain> && git push &`, `cd <plain> && x & git push` (round 4)
  - `(cd <plain> && git push) &`, `x && (cd <plain> && git push) &`, `( (cd <plain> && git push) ) &`, `{ (cd <plain> && git push); } &` (round 5)
  - `bash -c 'cd <plain> && git push' &`, `sh -c 'cd <plain>; git push' &`, `(bash -c 'cd <plain> && git push') &`, `bash -c 'bash -c "cd <plain> && git push"' &` (round 6)
  - `x || bash -c 'cd <plain> && git push' &`, `x | bash -c 'cd <plain> && git push' &`, `bash -c 'cd <plain> && git push' | cat &`, `(x || bash -c 'cd <plain> && git push') &` (round 6)
  - `cd <plain> && git -C sub push &`, where `<plain>/sub` exists (round 7)
- block message:
  - `cd <plain> && git push &` names the backgrounded cd and the way out without the `&`, and does not say "cannot resolve"
  - `(cd <plain> && git push) &` and `bash -c 'cd <plain> && git push' &` get the same wording and way out
  - `false && cd /tmp; cd <plain> && git push &` names both cds, uncertain then backgrounded, with both ways out
  - `cd "$X"; cd <plain> && git push &` names `$X` as unresolvable, then the backgrounded cd
  - `false && cd -P /tmp; git push` says `'cd /tmp' may not have taken effect`, and does not say "cannot resolve"
- refused, from a non-Orca cwd with a stale target:
  - `{ cd <stale>; }; git push`
  - `(cd <stale>); git push`: main already refuses it, and it must stay refused
  - `git -C <stale> push &` (round 7)
- allowed, from the stale cwd: `cd /tmp && git push`, `true && cd /tmp && git push`, `false || true && cd /tmp && git push`, `cd "$X"; cd /tmp; git push`, `(cd <plain> && git push)`, `bash -c 'cd <plain> && git push'`, `x || bash -c 'cd <plain> && git push'` and `cd <plain> && git -C sub push` without the `&`
- allowed, from the stale cwd, with the `&` (round 7): `git -C <plain> push &`, `(git -C <plain> push) &`, `bash -c 'git -C <plain> push' &`
- commit advice (`tests/hook-commit.test.sh`): `false && cd /tmp; git commit -m x` still reports the ticket's tree
- tool advice (`tests/hook-tool-advice.test.sh`): `{ cat f; }` gets the same answer as on main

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

- A cd whose effect bash does not carry into later segments (subshell, pipeline, background, after `||`) is fixed in this change, in the new reading's `git_seg` and the helper; `main_seg` stays verbatim — decided by: user (round 2, Q12).
- The cd rule:
  - A cd inside `( … )` moves the dir only until the `)`.
  - A cd in a pipeline, ended by a single `&`, after `||` (or `&&` after a `||`), or after `&&` once its list ends at `;` or a newline, is uncertain; later segments carry both dirs as candidates.
  - A cd that is certain is judged against its target only: the first command of a list, or a cd inside the same `&&` chain as the push (`x && cd /a && git push`).
  
  — decided by: user (round 2, Q13, changed from the recommendation to add the `&&` case).
- `{` and `}` are group delimiters, not command words. A cd inside a group carries on after it, unless the group is piped or backgrounded, in which case it is uncertain — decided by: user (round 2, Q14).
- `tokenize` records, per segment, the `( )` depth at its start and whether it is piped or backgrounded, in a new array only the new reading uses. Round 1 Q3's "assignment inside a subshell/group" uses the same depth — decided by: user (round 2, Q15).
- Q15's array holds the operators between segments instead of a depth number and two flags, because Q13 needs to tell `;`, `&&`, `||`, `|` and `&` apart. `{` and `}` stay words in `S_W` and only `git_seg` reads them as delimiters, so the tool advice does not change — decided by: propose, from the proposal review's findings on `tokenize`.
- Tests for round 2 are the refused and allowed cases listed under "cd that may not have taken effect". `(cd <orca>); git push` from a non-Orca cwd is asserted refused, not allowed, because main already refuses it — decided by: user (round 2, Q16, changed from the recommendation: corrected case, plus the `&&` cases).
- Follow-ups filed by the orchestrator: #380 (wrappers and `pushd`, pushes the hook does not see as git) and #381 (Edit/Write with a missing payload cwd) — decided by: user (round 1, Q1-D, Q5, Q10).

- A relative target read from a dir that is not known for certain stays unresolvable. It keeps the earlier candidates and adds each of them joined with the operand, where that dir exists — decided by: user (round 3, Q-A).
- `a || b && cd /tmp && git push`: the cd is certain for a push in the same `&&` chain, because bash reaches that push only if the cd succeeded, and uncertain once the chain ends. This settles the case Q13 named in both of its lists — decided by: user (round 3, Q-B).
- Three readings of Q12 and Q13 — read by propose, confirmed by: orca-session (round 3), which ran the last two in bash:
  - a certain absolute cd clears the candidates
  - `&` backgrounds the whole list, so `cd /tmp && true & git push` is refused from a stale cwd
  - `||` ends the `&&` chain, so `false && cd /tmp || git push` is refused from a stale cwd
- CDPATH stays as in round 1, Q1-C: a relative cd is unresolvable only when CDPATH is set in the hook's environment or in the command. The remaining gap is a known limit (see Risks) — decided by: orca-session, delegated by the user (round 3, Q-C).
- A list that ends with a single `&` makes every cd in it uncertain for a push inside that list too, so `cd /plain && git push &` and `x && cd /plain && git push &` stay refused from a stale cwd, as does `cd /plain && x & git push`. This is the exception to round 2's "a cd that is certain is judged against its target only". It is deliberately stricter than main and than bash, where the push inside the list would run in `/plain` — decided by: user (round 4, changed from the recommendation), on the code review's should-fix finding that `_gt_ctx` tests for a backgrounded list before it tests for the `&&` chain.
- The block message for a backgrounded cd does not say "cannot resolve", since the path resolves. It says the cd is uncertain because its list runs in the background, and gives running the push without the `&` as a way out — decided by: user (round 4).
- Any other uncertain cd whose target resolved is worded as one that may not have taken effect, and is named by its operand instead of the first word after `cd` — decided by: apply, from the code review's suggestion on the "cannot resolve" wording.
- A push inside a list that ends with a single `&` is also judged against the dir the list started from, at any nesting depth: one rule for bare lists, `{ … }` and `( … )`. So `(cd /plain && git push) &`, `x && (cd /plain && git push) &`, `( (cd /plain && git push) ) &` and `{ (cd /plain && git push); } &` are refused from a stale cwd, with round 4's block message. `(cd /plain && git push)` without the `&` stays judged against `/plain` only. Refusing more than main in these forms is accepted; allowing a push main refuses is not — decided by: user (round 5), on code review round 2's suggestion that round 4 left the backgrounded `( … )` open.
- A `HOME=`, `PWD=`, `CDPATH=`, `GIT_DIR=` or `GIT_WORK_TREE=` statement after `&&` is known for the rest of its `&&` chain and unknown once the chain ends. This reads round 1 Q3 and Q1-A the way round 2 Q13 and round 3 Q-B read a cd — decided by: apply, from code review round 2's should fix 2 (`_tv_set`).
- A push inside a backgrounded `bash -c '…' &` or `sh -c '…' &`, at any depth, is refused from a stale cwd like one in a backgrounded `( … )`, with the same block message. It covers the wrappers whose command the gate already reads, and adds none (#380). Without the `&`, `bash -c 'cd /plain && git push'` stays judged against `/plain` only. Any other spelling of a background line follows the same rule — decided by: user (round 5), applied to `bash -c` by orca-session (round 6).
- A `HOME=`, `PWD=`, `CDPATH=`, `GIT_DIR=` or `GIT_WORK_TREE=` statement inside a backgrounded list is read as it would be without the `&`, and its value stops at the end of that list — decided by: apply, under round 1 Q3, from propose's finding that round 5's rule made these values unknown, so `(GIT_DIR=<stale>/.git; git push) &` and `(HOME=<stale>; cd "$HOME" && git push) &` from a plain cwd were no longer refused.
- A backgrounded `bash -c` or `sh -c` after `||` or in a pipeline is refused like the same form with `( … )`; round 6 stands for these spellings too — decided by: orca-session, delegated by the user (round 7), on propose's finding that they were still allowed.
- The background rule covers a push whose directory depends on a cd in a list that ends with a single `&`. This narrows round 5's wording, which covered any push inside such a list. A literal absolute `-C` names its repo for certain, as main reads it, so `git -C /plain push &` stays allowed from a stale cwd, inside `( … ) &` and `bash -c '…' &` too. The same holds for a literal absolute `--git-dir` or `GIT_DIR=` where the gate already reads it as certain. A `-C` that cannot be resolved, and a relative `-C` after a cd in the same backgrounded list, stay judged against every candidate — decided by: orca-session, delegated by the user (round 7).

## Risks

- Known limit: a CDPATH that reaches only the command's shell (a `CLAUDE_ENV_FILE`, a sourced script, another runtime's shell) is not seen.
  - As observed on the user's machine, Claude Code's Bash tool runs a non-login, non-interactive `bash -c` that sources a shell snapshot and reads no profile. The snapshot sets only PATH. With CDPATH set in `.bashrc` and `.bash_profile`, it was empty in that shell. A CDPATH exported by the shell that launched Claude Code does reach the command, and the hook sees it too.
  - Reading every relative cd as unresolvable would not find the real dir, since the candidates are the dirs already known. It would also refuse ordinary relative cds into another repo whenever the cwd's gate is stale.
- More refusals: a push from a stale Orca cwd whose target the hook cannot read is refused even when that target is a plain repo. The message names both ways out.
- A backgrounded push into a plain repo (`cd /plain && git push &`, `(cd /plain && git push) &`, `bash -c 'cd /plain && git push' &`) is refused from a stale Orca cwd, although main allows it and bash would run it in `/plain` (rounds 4 to 6). The ways out are running the push without the `&`, or naming the repo with a literal absolute `-C` (round 7).
- Once its `&&` chain ends, a value set after `&&` is unknown and is not itself a candidate. So `true && HOME=<stale>; cd "$HOME" && git push` from a plain cwd is allowed, as on main.
- Known limit: `GIT_DIR=<plain>/.git git push`, with or without a `&`, is refused from a stale cwd, while `git --git-dir=<plain>/.git push` is allowed there. Main's reading skips the `GIT_DIR=` word and judges the cwd, and the union keeps everything main refuses (PR #144). This change does not alter it. The way out is `--git-dir` or `-C`.
- Known limit: a literal absolute `--git-dir` after a cd in the same backgrounded list (`cd /plain && git --git-dir=/plain/.git push &`) is refused from a stale cwd, because it does not drop the cd's candidates. The way out is `-C`, or no cd.
- bash 3.2 (macOS `/bin/bash`) runs this hook, and two constructs behave differently there without failing on bash 5 (code review round 2, should fix 1):
  - `printf -v` cannot set an array element. The per-level candidates go through a scalar, then a plain array assignment.
  - A plain `local NAME` leaves the name set, so "is it set" cannot tell whether a cd has a `HOME=` prefix. A separate flag says so.

  The test suite runs under the host's bash, so it does not catch either on Linux. Apply checked them by hand under bash 3.2.57. That check came before the fix for a backgrounded `bash -c` after `||` or in a pipeline, and was not repeated after it, because this host has no 3.2 binary. The line that fix added uses only `[ ]`, `&&` and `||`.
- The candidate set cannot name a *different* Orca repo behind `$X`; #68 (the pre-push hook) covers that.
- `read_target` runs per target per segment. It adds no subprocess beyond the existing `orca_root` and `abspath` calls, and a `cd -P`, a test for an existing dir, per target.
