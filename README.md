# Nursi

A free menu bar app that keeps your Mac awake while something needs it, then lets it sleep.

## Features

- **Sessions** for a set time, until a time of day, while an app is open, while a command runs, or while downloads finish.
- **Rules** that start on their own: apps, background processes, displays, power, battery, Wi-Fi, USB, Bluetooth, drives, sound output, processor load, days and times.
- **Closed-lid sessions** that end if the Mac gets hot or the battery runs low.
- **Battery saving:** when unplugged, rules keep the Mac working but let the display turn off. Sessions you start follow their own display switch.
- **What is keeping this Mac awake:** every app holding off sleep, plus a history of sessions and why each ended.
- **Global shortcuts, Apple Shortcuts and a `nursi` command.**
- No account, no tracking, no network connections.

## Getting started

Requires macOS 14 or later. Download `Nursi.dmg` from the latest release and drag Nursi to Applications. Without a Developer ID signature, macOS asks you to allow it once in System Settings > Privacy & Security.

## Usage

Click the cup for the panel. Right-click it to start or stop at once. For the terminal, open Settings > General and choose Copy Install Command, then:

```sh
nursi run -- make build
nursi start --for 90m --lid on
nursi why
```

`nursi help` lists everything.

## Development

Requires Xcode 27. No other dependencies.

```sh
cd mac
xcodebuild -project Nursi.xcodeproj -scheme Nursi -derivedDataPath build test
scripts/release.sh    # tests, then builds build/Nursi.dmg
scripts/icon.sh       # redraws the app icon
```

- `mac/Core`: the decisions, free of system calls where possible, and tested. Shared by the app and the command.
- `mac/App`: system events, power control and the interface.
- `mac/CLI`: the `nursi` command.
- `site`: the website, plain HTML, CSS and one script. Preview with `python3 -m http.server -d site`.

## Deployment

- **Site:** pushes to `main` publish `site/` to GitHub Pages. In the repository settings, set Pages > Source to GitHub Actions once.
- **App:** run `scripts/release.sh` and attach `build/Nursi.dmg` to a GitHub release. Set `SIGN_IDENTITY` and `NOTARY_PROFILE` to sign and notarize it.
