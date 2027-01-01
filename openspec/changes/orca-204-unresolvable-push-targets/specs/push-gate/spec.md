## ADDED Requirements

### Requirement: Unresolvable push targets are judged against every candidate

For an unresolvable push target (see "Which targets are unresolvable"), the PreToolUse hook SHALL judge the push against every candidate: the last resolved dir before the target and the payload cwd. It SHALL refuse the push when any candidate is an Orca repository whose gate marker is missing or stale.

#### Scenario: Command substitution as the cd target
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd "$(git rev-parse --show-toplevel)" && git push`
- **THEN** the hook exits 2

#### Scenario: A variable as the -C target
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `R=.; git -C "$R" push`
- **THEN** the hook exits 2

#### Scenario: A cd into a dir that does not exist
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd nonexistent-dir; git push`
- **THEN** the hook exits 2

#### Scenario: GIT_DIR as a prefix
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `GIT_DIR="$X" git push`
- **THEN** the hook exits 2

#### Scenario: An unresolvable target from a plain repository
- **WHEN** the payload cwd is a git repository without `.orca/config.json`
- **AND** the command is `cd "$X" && git push` or `git -C "$(pwd)" push`
- **THEN** the hook exits 0

#### Scenario: The block message lists the stale candidates
- **WHEN** a push is refused for an unresolvable target
- **THEN** stderr names the argument and lists each stale candidate dir, one per line, at most 10
- **AND** when there are more than 10, one more line reads `+ <N-10> dirs`

#### Scenario: The block message names every cause
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd "$X"; cd /plain && git push &`, where `/plain` is a plain repository
- **THEN** stderr says that `$X` cannot be resolved, then that `cd /plain` may not have taken effect because its list runs in the background
- **AND** it gives both ways out: naming the directory literally, and running the push without the `&`

### Requirement: Which targets are unresolvable

The hook SHALL treat a `cd`, `git -C`, `--git-dir`, `--work-tree`, `GIT_DIR=` or `GIT_WORK_TREE=` target as unresolvable when, after the `$PWD`/`$HOME` expansion, any of these holds:
- it holds `$`, a backtick, or a glob or brace character
- it uses a tilde form other than `~`, `~/` or `~+`
- it is `cd -`, or a relative `cd` under CDPATH
- it names a dir that does not exist at hook time

#### Scenario: A tilde form other than ~, ~/ and ~+
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd ~nobody && git push`, `cd ~- && git push` or `cd ~1 && git push`
- **THEN** the hook exits 2

#### Scenario: A relative cd under CDPATH
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `CDPATH=/tmp; cd p && git push`
- **THEN** the hook exits 2

### Requirement: A relative target from an uncertain dir keeps every candidate

When an earlier target was unresolvable, or an earlier `cd` may not have taken effect, the hook SHALL treat a relative target, or one using `$PWD` or `~+`, as unresolvable. It SHALL keep the earlier candidates and add each of them joined with the target, where that dir exists.

#### Scenario: The earlier candidate is stale
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd "$X"; cd sub; git push`, `git -C "$X" -C sub push` or `true || cd /tmp; cd sub; git push`
- **THEN** the hook exits 2

#### Scenario: Only the joined dir is stale
- **WHEN** the payload cwd is a plain directory whose `sub` is an Orca repository with a stale gate
- **AND** the command is `cd "$X"; cd sub; git push`
- **THEN** the hook exits 2

### Requirement: $PWD and $HOME are expanded before judging

The hook SHALL expand `$PWD`, `${PWD}` and `~+` to the reading's current dir, and `$HOME`, `${HOME}`, `~` and `~/` to `$HOME`, without eval. Where bash would use a plain literal `HOME=`/`PWD=` statement made earlier in the same command, the hook SHALL use that value. The hook SHALL judge the expanded path as a literal.

#### Scenario: $HOME into a plain repository
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd "$HOME/p" && git push`, where `$HOME/p` is a plain repository
- **THEN** the hook exits 0

#### Scenario: HOME set earlier in the command
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `HOME=<stale orca repo>; cd "$HOME" && git push`
- **THEN** the hook exits 2

#### Scenario: HOME as a prefix assignment
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `HOME=/tmp cd "$HOME" && git push`
- **THEN** the hook exits 2

### Requirement: A value set in the command lasts as long as its chain or backgrounded list

A `HOME=`, `PWD=`, `CDPATH=`, `GIT_DIR=` or `GIT_WORK_TREE=` statement after `&&` SHALL be known for the rest of its `&&` chain, and unknown once that chain ends. Inside a list ended by a single `&`, the hook SHALL read such a statement as it would without the `&`, and the value SHALL stop at the end of that list.

#### Scenario: A value set after && in the same chain
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `true && HOME=<stale orca repo> && cd "$HOME" && git push` or `true && GIT_DIR=<stale orca repo>/.git && git push`
- **THEN** the hook exits 2

#### Scenario: A value set after && once the chain has ended
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `true && HOME=/plain; cd "$HOME" && git push`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A value set inside a backgrounded list
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `(HOME=<stale orca repo>; cd "$HOME" && git push) &`, `(GIT_DIR=<stale orca repo>/.git; git push) &`, `export GIT_DIR=<stale orca repo>/.git && git push &` or `{ HOME=<stale orca repo>; cd "$HOME" && git push; } &`
- **THEN** the hook exits 2

#### Scenario: A value set after && inside a backgrounded list
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `true && GIT_DIR=<stale orca repo>/.git && git push &`
- **THEN** the hook exits 2

#### Scenario: A value set in a backgrounded list does not reach the push after it
- **WHEN** the payload cwd is a plain repository
- **AND** the command is `GIT_DIR=<stale orca repo>/.git & git push`
- **THEN** the hook exits 0

### Requirement: cd options and .. are read as bash reads them

The hook SHALL skip the `cd` options `-L`, `-P`, `-e`, `-@` and `--` and read the operand after them. It SHALL treat any other word after `cd` that starts with `-`, except a bare `-`, as unresolvable. It SHALL read `..` in a `cd` target logically unless `-P` is given, and physically with `-P`.

#### Scenario: cd -P into a stale repository
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `cd -P <stale orca repo> && git push`
- **THEN** the hook exits 2

#### Scenario: link/.. under -L and -P
- **WHEN** `link` is a symlink whose logical and physical parents are different repositories
- **THEN** `cd link/.. && git push` and `cd -P link/.. && git push` are each refused when the parent bash would enter is an Orca repository with a stale gate
- **AND** `cd link/.. && git push` is allowed only when neither reading reaches a stale repository: main's reading takes `link/..` physically, and already refuses it when only the physical parent is stale

### Requirement: A cd in a subshell or a group ends where bash ends it

The hook SHALL end a `cd` made inside `( … )` at the matching `)`. It SHALL read a `cd` inside `{ … }` as carrying on after the group, unless the group is in a pipeline or in a list ended by a single `&`. In that case the `cd` SHALL leave both the dir before the group and the dir after it as candidates.

#### Scenario: A cd inside a group
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `{ cd <stale orca repo>; }; git push`
- **THEN** the hook exits 2

#### Scenario: A piped or backgrounded group
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `{ cd /tmp; } | true; git push` or `{ cd /tmp; } & git push`
- **THEN** the hook exits 2

#### Scenario: A subshell cd main already gates
- **WHEN** the payload cwd is a plain directory
- **AND** the command is `(cd <stale orca repo>); git push`
- **THEN** the hook exits 2, as on main

### Requirement: A cd that may not have taken effect keeps the earlier dir as a candidate

A `cd` SHALL leave both the dir before it and the dir after it as candidates for later segments when it is:
- in a pipeline
- in a list ended by a single `&`, at any nesting depth, whether the list is bare, a `{ … }` or a `( … )`
- directly after `||`
- after `&&`, once its `&&` chain has ended

A `cd` inside `( … )` still ends at the `)`.

#### Scenario: A cd that may not have run
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `(cd /tmp); git push`, `cd /tmp | true; git push`, `cd /tmp & git push`, `true || cd /tmp; git push`, `false && cd /tmp; git push` or `[ -d /nope ] && cd /tmp; git push`
- **THEN** the hook exits 2

#### Scenario: A cd in a longer list
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `false || false && cd /tmp; git push`, `false && cd /tmp || git push`, `true || cd /tmp && git push` or `cd /tmp && true & git push`
- **THEN** the hook exits 2

#### Scenario: A push after a backgrounded list
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd /plain && x & git push`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: The block message for an uncertain cd
- **WHEN** a push is refused only because of a `cd` that may not have taken effect, and its target resolved
- **THEN** stderr says that `cd <dir>` may not have taken effect, and does not say that it cannot be resolved
- **AND** when only a list ended by a single `&` made it uncertain, stderr says that the list runs in the background and gives running the push without the `&` as a way out

### Requirement: A push inside a backgrounded list is judged against the dir the list started from

A push whose directory depends on a `cd` in a list ended by a single `&`, a relative `-C` after that `cd` included, SHALL also be judged against the dir the list started from. One rule SHALL cover a bare list, a `{ … }`, a `( … )`, and the command of a `bash -c` or `sh -c` in such a list, at any depth, after `||` or in a pipeline included.

#### Scenario: A push inside a backgrounded list
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd /plain && git push &`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A push inside a backgrounded list, after an && cd
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `x && cd /plain && git push &`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A push inside a backgrounded subshell
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `(cd /plain && git push) &` or `x && (cd /plain && git push) &`, where `/plain` is a plain repository
- **THEN** the hook exits 2
- **AND** stderr says that the list runs in the background and gives running the push without the `&` as a way out

#### Scenario: A push nested deeper in a backgrounded list
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `( (cd /plain && git push) ) &` or `{ (cd /plain && git push); } &`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A push inside a backgrounded bash -c
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `bash -c 'cd /plain && git push' &` or `sh -c 'cd /plain; git push' &`, where `/plain` is a plain repository
- **THEN** the hook exits 2
- **AND** stderr says that the list runs in the background and gives running the push without the `&` as a way out

#### Scenario: A bash -c nested in a backgrounded list or another bash -c
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `(bash -c 'cd /plain && git push') &` or `bash -c 'bash -c "cd /plain && git push"' &`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A backgrounded bash -c after || or in a pipeline
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `x || bash -c 'cd /plain && git push' &`, `x | bash -c 'cd /plain && git push' &`, `bash -c 'cd /plain && git push' | cat &` or `(x || bash -c 'cd /plain && git push') &`, where `/plain` is a plain repository
- **THEN** the hook exits 2

#### Scenario: A relative -C after a backgrounded cd
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd /plain && git -C sub push &`, where `/plain/sub` exists in a plain repository
- **THEN** the hook exits 2

### Requirement: A literal absolute -C in a backgrounded list names its repository

A push with a literal absolute `-C` to an existing dir SHALL be judged against that repository only, inside a list ended by a single `&` as outside one.

#### Scenario: A literal absolute -C into a plain repository
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `git -C /plain push &`, `(git -C /plain push) &` or `bash -c 'git -C /plain push' &`, where `/plain` is a plain repository
- **THEN** the hook exits 0

#### Scenario: A literal absolute -C into a stale repository
- **WHEN** the payload cwd is a plain repository
- **AND** the command is `git -C <stale orca repo> push &`
- **THEN** the hook exits 2

### Requirement: A cd that took effect is judged against its target only

A `cd` that is first in its list, or that follows an `&&` in the same `&&` chain as the push, SHALL be judged against its target only, unless it is in a pipeline, or its list or a list around it ends with a single `&` (see "A cd that may not have taken effect keeps the earlier dir as a candidate"). When that target is a resolvable absolute path, the hook SHALL drop the candidates left by earlier targets.

#### Scenario: A cd in the same && chain
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd /tmp && git push`, `true && cd /tmp && git push` or `false || true && cd /tmp && git push`
- **THEN** the hook exits 0

#### Scenario: A subshell without the &
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `(cd /plain && git push)`, where `/plain` is a plain repository
- **THEN** the hook exits 0

#### Scenario: A bash -c without the &
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `bash -c 'cd /plain && git push'` or `x || bash -c 'cd /plain && git push'`, where `/plain` is a plain repository
- **THEN** the hook exits 0

#### Scenario: A relative -C after a cd, without the &
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd /plain && git -C sub push`, where `/plain/sub` exists in a plain repository
- **THEN** the hook exits 0

#### Scenario: A certain absolute cd after an unresolvable one
- **WHEN** the payload cwd is an Orca repository with a stale gate
- **AND** the command is `cd "$X"; cd /tmp; git push`
- **THEN** the hook exits 0

### Requirement: A missing payload cwd still gates absolute push targets

For a Bash tool call whose payload cwd does not exist, the hook SHALL NOT exit before the push check. It SHALL judge absolute push targets.

#### Scenario: git -C into a stale repository from a missing cwd
- **WHEN** the payload cwd does not exist
- **AND** the command is `git -C <stale orca repo> push`
- **THEN** the hook exits 2

### Requirement: Main's push reading is kept

Push and commit detection SHALL remain the union of origin/main's reading and the new one: every push main refuses SHALL still be refused. Known limit: main's reading ignores a `GIT_DIR=` prefix or statement and judges the cwd, so `GIT_DIR=/plain/.git git push`, with or without a `&`, stays refused from a stale cwd, while `git --git-dir=/plain/.git push` is judged against `/plain` only.

#### Scenario: A literal target main already gates
- **WHEN** the command is `cd <stale orca repo> && git push`
- **THEN** the hook exits 2, as on main
