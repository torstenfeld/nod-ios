#!/bin/bash
# Builds the dSYM for the last ~/nod-build and uploads it to Sentry when the `sentry` CLI is installed and logged in.
set -euo pipefail
app=~/nod-build/xtool/NodApp.app/NodApp
dsym=~/nod-build/xtool/NodApp.dSYM
sentry=~/.local/bin/sentry

command -v dsymutil >/dev/null || { echo "dsymutil not installed, skipping"; exit 0; }
[ -f "$app" ] || { echo "app binary missing at $app (build first), skipping"; exit 0; }

dsymutil "$app" -o "$dsym"

if [ ! -x "$sentry" ]; then
  echo "sentry CLI not installed, skipping upload; dSYM at $dsym"
elif ! "$sentry" auth status >/dev/null 2>&1; then
  echo "sentry CLI not logged in, skipping upload; dSYM at $dsym"
else
  # this CLI has no --org/--project flags; it reads them from the environment
  SENTRY_ORG=my-org SENTRY_PROJECT=nod-ios "$sentry" debug-files upload "$dsym"
fi
