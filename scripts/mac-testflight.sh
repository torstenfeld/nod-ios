#!/bin/bash
# Builds an App Store archive on a Mac, uploads it to TestFlight and the dSYMs to Sentry.
# Usage (Git Bash): MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu -- bash -lc '/mnt/<drive>/<path>/scripts/mac-testflight.sh [--no-upload]'
# Builds the committed HEAD (git archive into ~/nod-release), never uncommitted changes. --no-upload exports the
# archive on the Mac and skips both the App Store Connect and the Sentry upload.
# Needs: a Mac reachable over SSH with Xcode signed in to your team, an xtool login with an App Store Connect
# API key, and ~/.config/nod-ios/testflight.env (outside the repo) with:
#   NOD_MAC=user@host            SSH target of the Mac
#   NOD_TEAM=ABCDE12345          Apple team ID
#   NOD_REMOTE=/path/on/mac      working directory on the Mac (absolute, no spaces or quotes)
#   NOD_XCODE=/Applications/Xcode.app/Contents/Developer
#   NOD_XCODE_IMAGE=/path/to/image.sparsebundle   (optional: disk image to mount when NOD_REMOTE is missing)
#   NOD_SENTRY_ORG=my-org        (optional: Sentry org and project for the dSYM upload; skipped when unset)
#   NOD_SENTRY_PROJECT=my-project
# The App Store Connect key is copied to the Mac for the build only and deleted there when the run ends.
# Telemetry keys come from ~/.config/nod-ios/env with NOD_ENV=testflight.
set -euo pipefail
SRC=$(cd "$(dirname "$0")/.." && pwd)
CONFIG=~/.config/nod-ios/testflight.env
[ -f "$CONFIG" ] || { echo "missing $CONFIG (see header of this script)"; exit 1; }
# shellcheck disable=SC1090
. "$CONFIG"
MAC=${NOD_MAC:?NOD_MAC missing in $CONFIG}
TEAM=${NOD_TEAM:?NOD_TEAM missing in $CONFIG}
REMOTE=${NOD_REMOTE:?NOD_REMOTE missing in $CONFIG}
XCODE=${NOD_XCODE:?NOD_XCODE missing in $CONFIG}
IMAGE=${NOD_XCODE_IMAGE:-}
[[ $TEAM =~ ^[A-Z0-9]{10}$ ]] || { echo "NOD_TEAM has an unexpected format"; exit 1; }
# Both end up single-quoted in remote shell commands, some of them deleting: allow plain absolute paths only.
for p in "$REMOTE" ${IMAGE:+"$IMAGE"}; do
  [[ $p =~ ^/[A-Za-z0-9._/-]+$ ]] || { echo "NOD_REMOTE/NOD_XCODE_IMAGE must be absolute paths without spaces or quotes"; exit 1; }
done
SSH=/mnt/c/Windows/System32/OpenSSH/ssh.exe
BUILD=$(date -u +%Y%m%d%H%M)
case "${1:-}" in
  "") UPLOAD=1 ;;
  --no-upload) UPLOAD=0 ;;
  *) echo "usage: $0 [--no-upload]"; exit 2 ;;
esac
mac() { "$SSH" -o BatchMode=yes "$MAC" "$@"; }
# One run at a time: runs share the remote tree, export options and the GUI launcher.
mkdir -p ~/.cache; exec 9>~/.cache/nod-testflight.lock; flock -n 9 || { echo "another TestFlight run is active"; exit 1; }

envfile=$(mktemp); OPTIONS=$(mktemp); KEY=
cleanup() { rm -f "$envfile" "$OPTIONS"; [ -z "$KEY" ] || mac "rm -f '$KEY'" || true; }
trap cleanup EXIT

# autocrlf: a Windows checkout seen from WSL would otherwise look modified everywhere
[ -z "$(git -C "$SRC" -c core.autocrlf=true status --porcelain)" ] \
  || echo "warning: uncommitted changes are not part of this build (building HEAD $(git -C "$SRC" rev-parse --short HEAD))"
STAGE=~/nod-release
rm -rf "$STAGE" && mkdir -p "$STAGE"
git -C "$SRC" archive HEAD | tar -x -C "$STAGE"
cd "$STAGE"
[ -f ~/.config/nod-ios/env ] && grep -v '^NOD_ENV=' ~/.config/nod-ios/env > "$envfile" || true
echo "NOD_ENV=testflight" >> "$envfile"
python3 scripts/inject-telemetry.py NodApp-Info.plist "$envfile"
~/.local/bin/xtool dev generate-xcode-project >/dev/null
python3 scripts/prepare-xcode-project.py xtool/.xtool-tmp . "$BUILD" "$TEAM"

[ -n "$IMAGE" ] && mac "[ -d '$(dirname "$REMOTE")' ] || hdiutil attach -nobrowse '$IMAGE' >/dev/null"
# App Store Connect API key from the xtool login: lets xcodebuild manage profiles and upload without an Apple ID session.
read -r KEY_ID ISSUER < <(python3 -c "import json,os;d=json.load(open(os.path.expanduser(\"~/.config/xtool/data/XTLAuthToken\")))[\"appStoreConnect\"][\"_0\"];print(d[\"id\"],d[\"issuerID\"])")
# Both end up in remote shell commands: accept only their documented formats.
[[ $KEY_ID =~ ^[A-Z0-9]{10}$ && $ISSUER =~ ^[0-9a-f-]{36}$ ]] || { echo "unexpected ASC key id/issuer format"; exit 1; }
KEYPATH=$REMOTE/keys/AuthKey_$KEY_ID.p8
AUTH="-authenticationKeyPath $KEYPATH -authenticationKeyID $KEY_ID -authenticationKeyIssuerID $ISSUER"
tar --exclude=.build --exclude=./xtool/NodApp.app --exclude=./xtool/NodApp.dSYM -czf - . \
  | mac "rm -rf '$REMOTE/src' && mkdir -p '$REMOTE/src' && tar -xzf - -C '$REMOTE/src'"

cat > "$OPTIONS" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$([ $UPLOAD = 1 ] && echo upload || echo export)</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
EOF
mac "cat > '$REMOTE/ExportOptions.plist'" < "$OPTIONS"

# Archive and export run as a .command in the Mac's logged-in GUI session: over SSH the login keychain is locked
# (errSecInternalComponent), and a signed archive is needed so entitlements and $(AppIdentifierPrefix) resolve.
printf 'XCODE=%q\nREMOTE=%q\nBUILD=%q\nAUTH=%q\nKEYPATH=%q\n' "$XCODE" "$REMOTE" "$BUILD" "$AUTH" "$KEYPATH" \
  | mac "cat > '$REMOTE/release.env'"
mac "cat > '$REMOTE/release.command' && chmod +x '$REMOTE/release.command'" <<'EOF'
#!/bin/bash
. "$(dirname "$0")/release.env"
trap 'rm -f "$KEYPATH"' EXIT
export DEVELOPER_DIR=$XCODE
rm -f "$REMOTE/release.done"
cd "$REMOTE/src"
# shellcheck disable=SC2086
if xcodebuild -workspace xtool/NodApp.xcworkspace -scheme NodApp-App -configuration Release -destination generic/platform=iOS \
    -archivePath "$REMOTE/out/NodApp-$BUILD.xcarchive" -derivedDataPath "$REMOTE/dd" -clonedSourcePackagesDirPath "$REMOTE/spm" \
    -allowProvisioningUpdates $AUTH archive > "$REMOTE/archive-$BUILD.log" 2>&1; then
  app="$REMOTE/out/NodApp-$BUILD.xcarchive/Products/Applications/NodApp-App.app"
  for b in "$app" "$app"/PlugIns/*.appex; do echo "== $(basename "$b")"; codesign -d --entitlements :- "$b" 2>/dev/null; done \
    > "$REMOTE/entitlements-$BUILD.txt"
  # shellcheck disable=SC2086
  xcodebuild -exportArchive -archivePath "$REMOTE/out/NodApp-$BUILD.xcarchive" -exportOptionsPlist "$REMOTE/ExportOptions.plist" \
    -exportPath "$REMOTE/out/export-$BUILD" -allowProvisioningUpdates $AUTH > "$REMOTE/export-$BUILD.log" 2>&1
  echo $? > "$REMOTE/release.done"
else
  echo 1 > "$REMOTE/release.done"
fi
rm -f "$KEYPATH"  # before closing the window; the trap covers an interrupted run
osascript -e 'tell application "Terminal" to close (every window whose name contains "release.command")' >/dev/null 2>&1 &
EOF
echo "== archive + export build $BUILD (Mac GUI session)"
# The key goes up last and release.command deletes it when it ends; cleanup() covers a run that never gets there.
KEY=$KEYPATH
python3 -c "import json,os;print(json.load(open(os.path.expanduser(\"~/.config/xtool/data/XTLAuthToken\")))[\"appStoreConnect\"][\"_0\"][\"pem\"])" \
  | mac "mkdir -p '$REMOTE/keys' && chmod 700 '$REMOTE/keys' && rm -f '$KEYPATH' && umask 077 && cat > '$KEYPATH'"
mac "rm -f '$REMOTE/release.done'; open -a Terminal '$REMOTE/release.command'"
for _ in $(seq 1 240); do mac "[ -f '$REMOTE/release.done' ]" && break; sleep 5; done
mac "cat > '$REMOTE/release-check.sh'" <<'EOF'
. "$(dirname "$0")/release.env"
grep -E 'error:|ARCHIVE (SUCCEEDED|FAILED)' "$REMOTE/archive-$BUILD.log" | tail -10
grep -E 'error|EXPORT (SUCCEEDED|FAILED)|Upload succeeded' "$REMOTE/export-$BUILD.log" 2>/dev/null | tail -10
echo "== entitlements"; grep -E '^==|keychain-access-groups|<string>' "$REMOTE/entitlements-$BUILD.txt" 2>/dev/null
[ "$(cat "$REMOTE/release.done" 2>/dev/null)" = 0 ]
EOF
mac "bash '$REMOTE/release-check.sh'" || { echo "archive/export failed or timed out, logs in $REMOTE"; exit 1; }

# dSYMs to Sentry (the logged-in sentry CLI lives in WSL).
if [ "$UPLOAD" = 0 ]; then
  echo "--no-upload: skipping Sentry dSYM upload"
elif [ -z "${NOD_SENTRY_ORG:-}" ] || [ -z "${NOD_SENTRY_PROJECT:-}" ]; then
  echo "NOD_SENTRY_ORG/NOD_SENTRY_PROJECT not set in $CONFIG, skipping Sentry dSYM upload"
elif [ -x ~/.local/bin/sentry ] && ~/.local/bin/sentry auth status >/dev/null 2>&1; then
  mkdir -p "$STAGE/archive-dsyms"
  mac "cd '$REMOTE/out/NodApp-$BUILD.xcarchive/dSYMs' && tar -czf - ." | tar -xzf - -C "$STAGE/archive-dsyms"
  SENTRY_ORG=$NOD_SENTRY_ORG SENTRY_PROJECT=$NOD_SENTRY_PROJECT ~/.local/bin/sentry debug-files upload "$STAGE/archive-dsyms" | tail -1
fi
echo "build $BUILD done"
