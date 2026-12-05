#!/usr/bin/env bash
# Captures GET endpoints from the Nod server over SSH and redacts them locally.
# The token is read on the server and never leaves it.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../NodKit/Tests/NodKitTests/Fixtures/nod-v0.10.3-2"
SSH="${SSH:-/c/Windows/System32/OpenSSH/ssh.exe}"
HOST="${NOD_SSH_HOST:?set NOD_SSH_HOST (SSH alias of the Nod server)}"
URL="${NOD_URL:?set NOD_URL (public URL of the Nod server)}"
ENVFILE="${NOD_SERVER_ENV:?set NOD_SERVER_ENV (path of the server .env holding NOD_AUTH_TOKEN)}"
mkdir -p "$OUT"

capture() { # name path
  local name="$1" path="$2" tmp
  tmp="$(mktemp)"
  "$SSH" "$HOST" "bash -s -- $path $URL $ENVFILE" > "$tmp" <<'REMOTE'
T=$(grep '^NOD_AUTH_TOKEN=' "$3" | cut -d= -f2- | tr -d '"')
curl -sS -f -H "Authorization: Bearer $T" "$2$1"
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
