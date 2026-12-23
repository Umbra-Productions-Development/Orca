#!/usr/bin/env bash
# The project gate. orca-lc gate runs it through the gate key in .orca/config.json; CI runs it directly.
set -e
shopt -s nullglob
cd "$(git rev-parse --show-toplevel)"
files=(bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh scripts/*.sh)
for f in "${files[@]}"; do bash -n "$f"; done
jq empty orca.example.json
# The index column (i/) is what is committed; the working-tree column depends on the cloning OS.
# An explicit exit, since set -e ignores a !-negated pipeline.
crlf=$(git ls-files --eol | awk '$1 == "i/crlf" || $1 == "i/mixed"'); if [ -n "$crlf" ]; then echo "gate: CRLF line endings in the index:"; echo "$crlf"; exit 1; fi
if command -v shellcheck >/dev/null; then shellcheck -S warning "${files[@]}"; else echo "gate: shellcheck not installed, skipped"; fi
if [ -x tests/run.sh ]; then tests/run.sh; fi
if command -v gitleaks >/dev/null; then gitleaks git --redact --no-banner .; else echo "gate: gitleaks not installed, skipped"; fi
