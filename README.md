# Nod iOS

A native iPhone client for [Nod](https://github.com/n8n-io/nod), the open-source personal agent from n8n that you run on your own machine or server.

Nod ships with a desktop app and a web UI. This app adds a native iPhone chat, a hands-free voice mode, one-tap approvals and a share extension that sends links and photos from other apps to your agent.

> Unofficial. This project is not affiliated with or endorsed by n8n.

## What it does

- **Chat.** Streaming replies, Markdown, approval cards, answer options, rich cards for common result types, attachments, and an offline outbox that sends once you are back online.
- **Voice mode.** Hands-free turns: speak, pause, hear the reply, speak again. Speech recognition runs on the device (German by default). Works with Bluetooth headsets and pauses for phone calls.
- **Scheduled.** What is running, what runs next and how the last runs went, with details for each schedule.
- **Apps and More.** Nod's own pages (apps, channels, usage, memory, vault) embedded in the app. The vault is behind Face ID.
- **Share extension.** Send links, text, images and PDFs from Safari, Instagram, Photos and other apps to Nod, with an optional comment.
- **Widget and deep links.** A home and lock screen launcher, plus `nodios://voice`, `nodios://chat` and `nodios://geplant` for Shortcuts and the Action Button.

## Requirements

- A running Nod server you can reach from the phone, for example over [Tailscale](https://tailscale.com). The app talks to the server's HTTP API with the server's access token (`NOD_AUTH_TOKEN`).
- iOS 16 or later. Built and tested against Nod v0.10.3. Nod's API is internal and changes often, so keep server and app versions in step.

On first launch you enter the server address (https only) and the token. The token stays in the iOS keychain.

## Privacy

Your messages, voice transcripts, shared items and attachments go only to the server you configured. The app has no account of its own and no ads.

Two optional telemetry channels exist. Both are off unless the build includes their keys, and both skip content, server addresses and tokens:

- **Crash and performance data** (Sentry): crash reports and load times. On by default when configured; can be switched off in *More → Privacy*.
- **Usage statistics** (self-hosted OpenPanel): only after the user opts in, and deleted from the device on withdrawal.

The privacy policy for the TestFlight build is in [PRIVACY.md](PRIVACY.md) (German and English).

## Project layout

| Path | What it is |
|---|---|
| `NodKit/` | Platform-independent Swift package: API client, server-sent events, chat state, outbox, voice turn logic, telemetry. Tested on Linux. |
| `Sources/NodApp/` | The SwiftUI app. |
| `Sources/NodShare/` | Share extension. |
| `Sources/NodWidget/` | Widget. |
| `scripts/` | Build, signing and release helpers. |
| `docs/` | Notes on the Nod API and on building from WSL. |

## Building

The app is a Swift package built with [xtool](https://github.com/xtool-org/xtool), so development works without a Mac. Release builds for TestFlight go through Xcode on a Mac.

### Run the tests

```sh
cd NodKit
swift test
```

### Development build (Linux or WSL with xtool)

1. Install xtool and the Darwin SDK as described in its README, and sign in with `xtool auth login`.
2. Build: `xtool dev build`. To install on a connected iPhone: `xtool dev run --usb`.

Notes for WSL: `scripts/wsl-xtool.sh` builds from a copy inside the Linux file system, and `docs/wsl-iphone-install.md` covers USB access to the iPhone.

### Optional telemetry keys

Builds pick up keys from an env file outside the repo (`~/.config/nod-ios/env`) and write them into the build copy of the Info.plist:

```sh
OPENPANEL_URL=https://openpanel.example.com
OPENPANEL_CLIENT_ID=...
OPENPANEL_CLIENT_SECRET=...   # write-only client; it ships inside the app, so treat it as public
SENTRY_DSN=https://...@....ingest.de.sentry.io/...
NOD_ENV=dev
```

Without the file, both channels stay off.

### TestFlight

`scripts/mac-testflight.sh` builds the committed `HEAD` (via `git archive`, uncommitted changes are left out). It generates an Xcode project from the package (`xtool dev generate-xcode-project` plus `scripts/prepare-xcode-project.py`), archives it on a Mac over SSH, uploads it to App Store Connect and sends debug symbols to Sentry. It reads the Mac address, Apple team ID, paths and the optional Sentry org/project (`NOD_SENTRY_ORG`, `NOD_SENTRY_PROJECT`; without them the symbol upload is skipped) from `~/.config/nod-ios/testflight.env`; the header of the script lists the keys. `--no-upload` only exports the archive and skips both uploads. The App Store Connect key is copied to the Mac for the build and deleted there afterwards.

## Status

Personal project, distributed to a small group through TestFlight. Expect rough edges.

## Contributing

Issues and pull requests are welcome. Please run the NodKit tests before opening a pull request.

A pre-commit hook in `scripts/hooks` runs gitleaks on staged changes. Enable it with `git config core.hooksPath scripts/hooks`.

## License

[MIT](LICENSE). Nod itself is a separate project with its own license; this repository contains no Nod code.
