# Design: the test lock sees through a case-variant file name

## Context

`test_lock` builds the physical path `m` (relative path resolved against the payload cwd, `.`/`..` collapsed as text, then `readlink -f` for a symlinked file or `abspath` otherwise) and blocks when `grep -qE "$testGlob" <<<"$m"` matches and the worktree's `orca-allow-test-edits` marker is absent. `abspath` sends each existing directory through `cd -P && pwd -P`, which may or may not return the on-disk case depending on the platform; the basename always keeps the typed case. The default globs written by `orca-lc init` (`\.test\.tsx?$`, `_test\.go$`, `[._-](test|spec)\.[^/\\]*$`) and this repo's `[/\\]tests[/\\]` are case-sensitive.

## The match

When `testGlob` is set, decide the case flag from the filesystem itself just before the glob match (with no `testGlob` there is nothing to match and no probe runs):

1. If `m` does not exist, keep `grep -qE`. A missing file overwrites no test.
2. Otherwise compute the swapped spelling `s`: `m` with ASCII letters swapped (`tr a-zA-Z A-Za-z`) below the repo root `froot`, which stays as written, so a case-sensitive mount point above a case-insensitive repo (WSL `/mnt/c`, a Linux casefold mount) cannot fail the probe (PR #324 review). When `m` is not under `froot`, the whole path is swapped. Guard against `$(...)` stripping a trailing newline in the name (append and strip a sentinel `.`, which `tr` leaves alone; a letter such as `x` would be swapped and not stripped).
3. If `s` differs from `m` and `[ "$s" -ef "$m" ]`, the path resolves case-insensitively: match with `grep -qiE`. Else `grep -qE`.

This is bash 3.2 safe (no `${m~~}`), needs no `uname` branch, and covers directory components as well as the basename, since every letter below the repo root is swapped. A path with no letters below the repo root swaps to itself and keeps `-qE`: `-ef` of a path with itself proves nothing, and `-i` would apply to the repo root too, where its letters were never probed (PR #324 local review).

## Tests

In `tests/pretool-edit-lock.test.sh` (a test edit: `orca-lc test-lock on`, reason in the commit body, `test-lock off`):

Two locked repos, each with a case-sensitive glob that matches only one part of the path, so the basename and a directory are each tested alone (one repo matching both would let either part carry the match and hide a miss in the other):

- `base`: glob `\.test\.sh$`, existing test `src/a.test.sh`; the case variant is the basename `src/a.TEST.sh`.
- `dir`: glob `[/\\]tests[/\\]`, existing test `tests/a.sh`; the case variant is the directory `TESTS/a.sh`.

- Skipped unless the test's temp dir is case-insensitive (`[ -e src/A.TEST.SH ]` in `base`): Edit, Write and MultiEdit of `src/a.TEST.sh` and `TESTS/a.sh` exit 2 with the block reason; after `test-lock on`, they exit 0.
- Otherwise (case-sensitive filesystem): Edit of `src/b.TEST.sh`, which does not exist, exits 0; then `src/a.TEST.sh` is created beside the test and its Edit exits 0 too. (Guards against `-i` being applied unconditionally.)

On this Linux machine the case-insensitive cases skip; the issue's "Verified on macOS" box stays unchecked until someone runs the gate on macOS.

## Decisions

- Probe the filesystem, not the OS: when `m` exists and its case-swapped spelling is the same file (`-ef`), match `testGlob` with `grep -qiE`. Chosen over the issue's `uname`-based `-i` (misses WSL `/mnt/c` and Linux casefold, over-blocks on case-sensitive APFS) and the on-disk basename lookup (larger, leaves directory case open) — user (recommended, accepted in grilling).
- A new file whose case-variant name matches no existing test file is not blocked; it overwrites no test. Out of scope, #306 covers it — user (recommended, accepted in grilling).
- A user `testGlob` relying on case (such as `[A-Z]`) is read case-insensitively on case-insensitive filesystems. Accepted; noted in Risks and README's `testGlob` row — user (recommended, accepted in grilling).
- Tests as above, in the existing `tests/pretool-edit-lock.test.sh`; the case-insensitive cases skip where `touch a; [ -e A ]` is false, and the macOS verification box stays unchecked — user (recommended, accepted in grilling).
- `.openspec.yaml` uses `skip_specs: true`, no spec deltas, as sibling changes do — user (recommended, accepted in grilling).

## Risks

- On a case-insensitive filesystem, a `testGlob` with case-specific classes or literals (`[A-Z]`, `Spec\.`) now also matches other spellings, so it may block more than it did. Over-blocking only; README says so.
- Mixed case sensitivity inside the repo: a path below the repo root that crosses both case-sensitive and case-insensitive directories (per-directory case folding: Linux `chattr +F`, Windows per-directory case sensitivity). The swap flips every component below the root, so one case-sensitive component fails the probe and the match stays case-sensitive; a case-variant spelled only in the case-insensitive part still gets through. Mount points and directories above the repo root are not swapped and do not count (PR #324 review). #306 replaces the mechanism.
- Non-ASCII letters are not swapped (`tr` on ASCII ranges), so a case variant in a non-ASCII letter is not detected. Default globs are ASCII.
- A case-variant name of a file that does not exist yet passes (Decisions); writing it on a case-insensitive filesystem cannot touch an existing test, because none exists under any spelling.
- Untested here: every case-insensitive case, on this Linux machine. They run on macOS and native Windows.
