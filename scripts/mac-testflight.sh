#!/bin/bash
# Builds an App Store archive on the MacBook and uploads it to TestFlight.
# Usage (Git Bash): MSYS_NO_PATHCONV=1 wsl.exe -d Ubuntu -- bash -lc '/mnt/c/src/nod-ios/scripts/mac-testflight.sh [--no-upload]'
# Needs: a Mac reachable over SSH with Xcode signed in to your team, an xtool login with an App Store Connect
# API key, and ~/.config/nod-ios/testflight.env (outside the repo) with:
#   NOD_MAC=user@host            SSH target of the Mac
#   NOD_TEAM=ABCDE12345          Apple team ID
#   NOD_REMOTE=/path/on/mac      working directory on the Mac
#   NOD_XCODE=/Applications/Xcode.app/Contents/Developer
#   NOD_XCODE_IMAGE=/path/to/image.sparsebundle   (optional: disk image to mount when NOD_REMOTE is missing)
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
SSH=/mnt/c/Windows/System32/OpenSSH/ssh.exe
BUILD=$(date -u +%Y%m%d%H%M)
UPLOAD=1; [ "${1:-}" = "--no-upload" ] && UPLOAD=0
mac() { "$SSH" -o BatchMode=yes "$MAC" "$@"; }
# One run at a time: runs share the remote tree, export options and the GUI launcher.
mkdir -p ~/.cache; exec 9>~/.cache/nod-testflight.lock; flock -n 9 || { echo "another TestFlight run is active"; exit 1; }

rsync -a --delete --exclude .git --exclude .build --exclude /xtool --exclude .superpowers --exclude NodKit/.build \
  "$SRC"/ ~/nod-build/
cd ~/nod-build
envfile=$(mktemp); trap 'rm -f "$envfile"' EXIT
[ -f ~/.config/nod-ios/env ] && grep -v '^NOD_ENV=' ~/.config/nod-ios/env > "$envfile" || true
echo "NOD_ENV=testflight" >> "$envfile"
python3 scripts/inject-telemetry.py NodApp-Info.plist "$envfile"
~/.local/bin/xtool dev generate-xcode-project >/dev/null
python3 scripts/prepare-xcode-project.py xtool/.xtool-tmp . "$BUILD" "$TEAM"

[ -n "$IMAGE" ] && mac "[ -d $(dirname "$REMOTE") ] || hdiutil attach -nobrowse $IMAGE >/dev/null"
# App Store Connect API key from the xtool login: lets xcodebuild manage profiles and upload without an Apple ID session.
read -r KEY_ID ISSUER < <(python3 -c "import json,os;d=json.load(open(os.path.expanduser(\"~/.config/xtool/data/XTLAuthToken\")))[\"appStoreConnect\"][\"_0\"];print(d[\"id\"],d[\"issuerID\"])")
# Both end up in remote shell commands: accept only their documented formats.
[[ $KEY_ID =~ ^[A-Z0-9]{10}$ && $ISSUER =~ ^[0-9a-f-]{36}$ ]] || { echo "unexpected ASC key id/issuer format"; exit 1; }
python3 -c "import json,os;print(json.load(open(os.path.expanduser(\"~/.config/xtool/data/XTLAuthToken\")))[\"appStoreConnect\"][\"_0\"][\"pem\"])"   | mac "mkdir -p $REMOTE/keys && chmod 700 $REMOTE/keys && rm -f $REMOTE/keys/AuthKey_$KEY_ID.p8 && umask 077 && cat > $REMOTE/keys/AuthKey_$KEY_ID.p8"
AUTH="-authenticationKeyPath $REMOTE/keys/AuthKey_$KEY_ID.p8 -authenticationKeyID $KEY_ID -authenticationKeyIssuerID $ISSUER"
tar --exclude=.build --exclude=./xtool/NodApp.app --exclude=./xtool/NodApp.dSYM -czf - . \
  | mac "rm -rf $REMOTE/src && mkdir -p $REMOTE/src && tar -xzf - -C $REMOTE/src"

OPTIONS=$(mktemp); trap 'rm -f "$envfile" "$OPTIONS"' EXIT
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
mac "cat > $REMOTE/ExportOptions.plist" < "$OPTIONS"

echo "== archive build $BUILD"
mac "cd $REMOTE/src && export DEVELOPER_DIR=$XCODE && xcodebuild -workspace xtool/NodApp.xcworkspace -scheme NodApp-App \
  -configuration Release -destination generic/platform=iOS -archivePath $REMOTE/out/NodApp-$BUILD.xcarchive \
  -derivedDataPath $REMOTE/dd -clonedSourcePackagesDirPath $REMOTE/spm CODE_SIGNING_ALLOWED=NO archive > $REMOTE/archive-$BUILD.log 2>&1; \
  rc=\$?; grep -E 'error:|ARCHIVE (SUCCEEDED|FAILED)' $REMOTE/archive-$BUILD.log | tail -20; exit \$rc" \
  || { echo "archive failed, log: $REMOTE/archive-$BUILD.log"; exit 1; }
echo "== export ($([ $UPLOAD = 1 ] && echo upload || echo local)) in the Mac GUI session (keychain is locked over SSH)"
mac "cat > $REMOTE/export.command && chmod +x $REMOTE/export.command" <<EOF
#!/bin/bash
export DEVELOPER_DIR=$XCODE
rm -f $REMOTE/export.done
xcodebuild -exportArchive -archivePath $REMOTE/out/NodApp-$BUILD.xcarchive -exportOptionsPlist $REMOTE/ExportOptions.plist \
  -exportPath $REMOTE/out/export-$BUILD -allowProvisioningUpdates $AUTH > $REMOTE/export.log 2>&1
echo \$? > $REMOTE/export.done
osascript -e "tell application \"Terminal\" to close (every window whose name contains \"export.command\")" >/dev/null 2>&1 &
EOF
mac "rm -f $REMOTE/export.done; open -a Terminal $REMOTE/export.command"
for _ in $(seq 1 120); do mac "[ -f $REMOTE/export.done ]" && break; sleep 5; done
mac "grep -E \"error|EXPORT (SUCCEEDED|FAILED)|Upload succeeded\" $REMOTE/export.log | tail -15; [ \"\$(cat $REMOTE/export.done 2>/dev/null)\" = 0 ]" \
  || { echo "export/upload failed or timed out, log: $REMOTE/export.log"; exit 1; }

# dSYMs to Sentry (the logged-in sentry CLI lives in WSL).
rm -rf ~/nod-build/archive-dsyms && mkdir -p ~/nod-build/archive-dsyms
mac "cd $REMOTE/out/NodApp-$BUILD.xcarchive/dSYMs && tar -czf - ." | tar -xzf - -C ~/nod-build/archive-dsyms
if [ -x ~/.local/bin/sentry ] && ~/.local/bin/sentry auth status >/dev/null 2>&1; then
  SENTRY_ORG=my-org SENTRY_PROJECT=nod-ios ~/.local/bin/sentry debug-files upload ~/nod-build/archive-dsyms | tail -1
fi
echo "build $BUILD done"
