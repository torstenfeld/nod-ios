#!/bin/bash
# Builds the dSYM for the last ~/nod-build and uploads it to Sentry when the `sentry` CLI is installed and logged in
# and NOD_SENTRY_ORG/NOD_SENTRY_PROJECT are set in ~/.config/nod-ios/testflight.env.
set -euo pipefail
app=~/nod-build/xtool/NodApp.app/NodApp
dsym=~/nod-build/xtool/NodApp.dSYM
sentry=~/.local/bin/sentry
CONFIG=~/.config/nod-ios/testflight.env
# shellcheck disable=SC1090
[ ! -f "$CONFIG" ] || . "$CONFIG"
ORG=${NOD_SENTRY_ORG:-} PROJECT=${NOD_SENTRY_PROJECT:-}

command -v dsymutil >/dev/null || { echo "dsymutil not installed, skipping"; exit 0; }
[ -f "$app" ] || { echo "app binary missing at $app (build first), skipping"; exit 0; }

dsymutil "$app" -o "$dsym"

if [ -z "$ORG" ] || [ -z "$PROJECT" ]; then
  echo "NOD_SENTRY_ORG/NOD_SENTRY_PROJECT not set in $CONFIG, skipping upload; dSYM at $dsym"
elif [ ! -x "$sentry" ]; then
  echo "sentry CLI not installed, skipping upload; dSYM at $dsym"
elif ! "$sentry" auth status >/dev/null 2>&1; then
  echo "sentry CLI not logged in, skipping upload; dSYM at $dsym"
else
  # this CLI has no --org/--project flags; it reads them from the environment
  SENTRY_ORG=$ORG SENTRY_PROJECT=$PROJECT "$sentry" debug-files upload "$dsym"
fi
