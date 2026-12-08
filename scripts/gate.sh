#!/usr/bin/env bash
# The project gate. orca-lc gate runs it through the gate key in .orca/config.json; CI runs it directly.
set -e
shopt -s nullglob
cd "$(git rev-parse --show-toplevel)"
files=(bin/orca-lc install.sh hooks/*.sh .githooks/pre-push examples/stack/*.sh scripts/*.sh)
for f in "${files[@]}"; do bash -n "$f"; done
jq empty orca.example.json
if command -v shellcheck >/dev/null; then shellcheck -S warning "${files[@]}"; else echo "gate: shellcheck not installed, skipped"; fi
if [ -x tests/run.sh ]; then tests/run.sh; fi
if command -v gitleaks >/dev/null; then gitleaks git --redact --no-banner .; else echo "gate: gitleaks not installed, skipped"; fi
