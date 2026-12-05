#!/usr/bin/env bash
# Captures GET endpoints from the Nod server over SSH and redacts them locally into Fixtures/raw/ (git-ignored).
# The token is read on the server and never leaves it. The committed fixtures in nod-v0.10.3-2/ are synthetic:
# compare a capture with them to spot contract changes, then edit the synthetic files by hand.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../NodKit/Tests/NodKitTests/Fixtures/raw"
SSH="${SSH:-/c/Windows/System32/OpenSSH/ssh.exe}"
HOST="${NOD_SSH_HOST:?set NOD_SSH_HOST (SSH alias of the Nod server)}"
URL="${NOD_URL:?set NOD_URL (public URL of the Nod server)}"
ENVFILE="${NOD_SERVER_ENV:?set NOD_SERVER_ENV (path of the server .env holding NOD_AUTH_TOKEN)}"
[[ $URL == https://* ]] || { echo "NOD_URL must start with https://"; exit 1; }
mkdir -p "$OUT"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
trap 'exit 130' INT TERM
FAILED=0

# Runs on the server: the header goes to curl on stdin, so the token is in no process's argv.
REMOTE='T=$(grep "^NOD_AUTH_TOKEN=" "$3" | cut -d= -f2- | tr -d "\"")
printf "Authorization: Bearer %s\n" "$T" | curl -sS -f -H @- "$2$1"'

capture() { # name path
  local name="$1" path="$2"
  if "$SSH" "$HOST" "bash -s -- $(printf '%q ' "$path" "$URL" "$ENVFILE")" <<<"$REMOTE" > "$TMP/$name.raw" \
    && python -I "$HERE/redact.py" < "$TMP/$name.raw" > "$TMP/$name.json"; then
    mv "$TMP/$name.json" "$OUT/$name.json"; echo "ok   $name"
  else
    FAILED=1; echo "FAIL $name ($path)"
  fi
}

capture state /api/state
capture schedules /api/schedules
capture tasks /api/tasks
capture preferences /api/preferences
capture configuration /api/configuration
capture speech /api/speech
capture messages /api/messages
exit "$FAILED"
