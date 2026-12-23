#!/bin/bash
# Probe the app via LaunchServices. A terminal's privacy grants are not app grants.
set -euo pipefail
umask 077
app="$HOME/Applications/TypeDuo Agent Beta.app"
[[ -d "$app" && ! -L "$app" ]]
: "${TEAM_ID:?Specify expected signing team}"
[[ "$TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
codesign --verify --strict --deep -R '=anchor apple generic and identifier "app.typeduo.agent.beta" and certificate leaf[subject.OU] = "'"$TEAM_ID"'"' "$app"
work=$(mktemp -d)
trap 'rm -f "$work/status"; rmdir "$work"' EXIT
open -n -W -g --stdout "$work/status" "$app" --args --status
test -s "$work/status"
cat "$work/status"
