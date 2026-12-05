#!/bin/bash
# Usage (from Git Bash): MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu -- bash -lc '/mnt/<drive>/<path>/scripts/wsl-xtool.sh dev build'
# /mnt/e (DrvFs) breaks the index store's renames, so the build runs on a native copy in ~/nod-build.
set -euo pipefail
rsync -a --delete --exclude .git --exclude .build --exclude /xtool --exclude .superpowers --exclude NodKit/.build \
  "$(cd "$(dirname "$0")/.." && pwd)"/ ~/nod-build/
python3 ~/nod-build/scripts/inject-telemetry.py ~/nod-build/NodApp-Info.plist ~/.config/nod-ios/env
cd ~/nod-build
exec ~/.local/bin/xtool "$@"
