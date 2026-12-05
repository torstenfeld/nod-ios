#!/bin/bash
# Builds the dSYM for the last ~/nod-build and uploads it to Sentry when sentry-cli and a token exist.
set -euo pipefail
envfile=~/.config/nod-ios/env
app=~/nod-build/xtool/NodApp.app/NodApp
dsym=~/nod-build/xtool/NodApp.dSYM

dsymutil "$app" -o "$dsym"

# Read only SENTRY_AUTH_TOKEN; never source the file.
token=""
[ -f "$envfile" ] && token="$(sed -n 's/^SENTRY_AUTH_TOKEN=//p' "$envfile" | tail -n1 | tr -d '\r"'"'")"

if ! command -v sentry-cli >/dev/null; then
  echo "sentry-cli not installed, skipping upload; dSYM at $dsym"
elif [ -z "$token" ]; then
  echo "SENTRY_AUTH_TOKEN missing in $envfile, skipping upload; dSYM at $dsym"
else
  SENTRY_AUTH_TOKEN="$token" sentry-cli --url https://de.sentry.io debug-files upload \
    --org my-org --project nod-ios "$dsym"
fi
