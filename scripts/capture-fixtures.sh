#!/usr/bin/env bash
# Captures GET endpoints from the Nod server over SSH and redacts them locally.
# The token is read on the server and never leaves it.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../NodKit/Tests/NodKitTests/Fixtures/nod-v0.10.3-2"
SSH="${SSH:-/c/Windows/System32/OpenSSH/ssh.exe}"
HOST="${HOST:-nod-server}"
mkdir -p "$OUT"

capture() { # name path
  local name="$1" path="$2" tmp
  tmp="$(mktemp)"
  "$SSH" "$HOST" "bash -s -- $path" > "$tmp" <<'REMOTE'
T=$(grep '^NOD_AUTH_TOKEN=' /path/to/nod/.env | cut -d= -f2- | tr -d '"')
curl -sS -f -H "Authorization: Bearer $T" "https://nod.example.ts.net$1"
REMOTE
  if [ $? -eq 0 ] && python -I "$HERE/redact.py" < "$tmp" > "$OUT/$name.json.new"; then
    mv "$OUT/$name.json.new" "$OUT/$name.json"; echo "ok   $name"
  else
    rm -f "$OUT/$name.json.new"; echo "SKIP $name ($path failed)"
  fi
  rm -f "$tmp"
}

capture state /api/state
capture schedules /api/schedules
capture tasks /api/tasks
capture preferences /api/preferences
capture configuration /api/configuration
capture speech /api/speech
capture messages /api/messages
