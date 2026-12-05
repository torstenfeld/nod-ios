#!/usr/bin/env python3
"""Usage: inject-telemetry.py <plist> <envfile>. Writes telemetry keys into the plist's NodTelemetry dict."""
import plistlib
import sys

MAP = {
    "OPENPANEL_URL": "OpenPanelURL",
    "OPENPANEL_CLIENT_ID": "OpenPanelClientID",
    "OPENPANEL_CLIENT_SECRET": "OpenPanelClientSecret",
    "SENTRY_DSN": "SentryDSN",
    "NOD_ENV": "Environment",
}


def main(plist_path, env_path):
    try:
        lines = open(env_path, encoding="utf-8").read().splitlines()
    except FileNotFoundError:
        return
    except (OSError, UnicodeDecodeError) as e:
        print(f"telemetry env file unreadable ({type(e).__name__}), skipping", file=sys.stderr)
        return
    found = {}
    for line in lines:
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k, v = k.strip().removeprefix("export ").strip(), v.strip()
        # shortcut: strips one matching quote pair only, no escapes or inline comments
        if len(v) >= 2 and v[0] == v[-1] and v[0] in "\"'":
            v = v[1:-1]
        if k in MAP and v:
            found[MAP[k]] = v
    if not found:
        return
    with open(plist_path, "rb") as f:
        plist = plistlib.load(f)
    plist["NodTelemetry"] = found
    with open(plist_path, "wb") as f:
        plistlib.dump(plist, f)
    print("telemetry keys injected: " + ", ".join(sorted(found)))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
