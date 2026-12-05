#!/bin/bash
# Tests for inject-telemetry.py with fake values. Run in WSL bash.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
src="$here/../NodApp-Info.plist"
t="$(mktemp -d)"; trap 'rm -rf "$t"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
dict() { python3 -c 'import plistlib,sys; print(sorted(plistlib.load(open(sys.argv[1],"rb")).get("NodTelemetry",{}).items()))' "$1"; }

cp "$src" "$t/p1.plist"
cat > "$t/full.env" <<'EOF'
# comment
OPENPANEL_URL=https://op.example.org
OPENPANEL_CLIENT_ID=cid
OPENPANEL_CLIENT_SECRET=sec
SENTRY_DSN=https://k@sentry.example.org/1
NOD_ENV=dev
EOF
out="$(python3 "$here/inject-telemetry.py" "$t/p1.plist" "$t/full.env")"
want="[('Environment', 'dev'), ('OpenPanelClientID', 'cid'), ('OpenPanelClientSecret', 'sec'), ('OpenPanelURL', 'https://op.example.org'), ('SentryDSN', 'https://k@sentry.example.org/1')]"
[ "$(dict "$t/p1.plist")" = "$want" ] || fail "full env: $(dict "$t/p1.plist")"
for v in op.example.org cid sec sentry.example.org; do
  case "$out" in *"$v"*) fail "stdout leaks value $v";; esac
done
for k in OpenPanelURL OpenPanelClientID OpenPanelClientSecret SentryDSN Environment; do
  case "$out" in *"$k"*) ;; *) fail "stdout missing key name $k";; esac
done

cp "$src" "$t/p2.plist"
printf 'OPENPANEL_URL=https://op.example.org\nSENTRY_DSN=\nOTHER=x\n' > "$t/partial.env"
python3 "$here/inject-telemetry.py" "$t/p2.plist" "$t/partial.env" >/dev/null
[ "$(dict "$t/p2.plist")" = "[('OpenPanelURL', 'https://op.example.org')]" ] || fail "partial: $(dict "$t/p2.plist")"

cp "$src" "$t/p3.plist"
python3 "$here/inject-telemetry.py" "$t/p3.plist" "$t/nope.env" >/dev/null
cmp "$src" "$t/p3.plist" || fail "missing env changed plist"

cp "$src" "$t/p4.plist"
printf 'export OPENPANEL_URL="https://op.example.org"
NOD_ENV=dev
' > "$t/crlf.env"
python3 "$here/inject-telemetry.py" "$t/p4.plist" "$t/crlf.env" >/dev/null
[ "$(dict "$t/p4.plist")" = "[('Environment', 'dev'), ('OpenPanelURL', 'https://op.example.org')]" ] || fail "crlf/export: $(dict "$t/p4.plist")"

printf 'ÿþ=
' > "$t/bad.env"; cp "$src" "$t/p5.plist"
python3 "$here/inject-telemetry.py" "$t/p5.plist" "$t/bad.env" >/dev/null 2>&1
cmp "$src" "$t/p5.plist" || fail "bad env changed plist"

echo "PASS"
