# ProPresenter Kefas Bridge

A Mac app that sends the lyrics on your ProPresenter slides to [Kefas](https://kefas.app) the moment
you change slides, so people can follow along on their phones.

It lives in the menu bar: close the window and the bridge keeps running. Native SwiftUI with
Liquid Glass on macOS 26 (Tahoe), standard materials on macOS 15 (Sequoia).

<p align="center">
  <img src="docs/screenshots/window-light.png" width="380" alt="The bridge window while live: the state, the lyric Kefas shows now (English, from the slide notes) and the Activity Log">
  <img src="docs/screenshots/window-dark.png" width="380" alt="The same window in the dark appearance">
</p>

## What it does

- **Real time.** Reads ProPresenter's slide stream (no polling) and sends every new lyric to Kefas.
- **Translations from slide notes.** When a slide's text contains a trigger (by default
  `Current Slide Notes`), the notes are sent instead, in a second language.
- **Auto-Discover.** Finds ProPresenter on this Mac and on your network.
- **Reconnects** when ProPresenter goes away, and stops after the number of attempts you set.
- **Menu bar item** showing the state, what Kefas shows now, and Start/Stop.
- **Your token stays in the Keychain**, and is only sent to Kefas.

<p align="center">
  <img src="docs/screenshots/panel-dark.png" width="320" alt="The menu bar panel: live state, the lyric on Kefas, Stop Bridge, and rows for the window, Settings and Quit">
</p>

## Requirements

- macOS 15 Sequoia or later (Liquid Glass on macOS 26 Tahoe)
- ProPresenter 7 or later with Network turned on
- A Kefas account with an API token

## Install

1. Download `ProPresenter-Kefas-Bridge-<version>-mac.zip` from the
   [latest release](https://github.com/jopterhorst/propresenter-kefas-bridge/releases/latest),
   unzip it and move **ProPresenter Kefas Bridge** to Applications.
2. The app is not notarized, so macOS blocks it the first time. Open it once, then go to
   **System Settings › Privacy & Security** and click **Open Anyway**. Or run:
   ```bash
   xattr -d com.apple.quarantine "/Applications/ProPresenter Kefas Bridge.app"
   ```
3. On first connect macOS asks whether the app may find devices on your local network: click
   **Allow**. Without it the app cannot reach ProPresenter.

Coming from the Electron version (2026.12.0 and earlier)? Enter your Kefas token once more in
Settings; the other settings start at their defaults.

## Getting started

1. **ProPresenter:** open **Settings › Network**, turn on **Network** and note the port.
2. **Kefas:** create an API token in your Kefas account.
3. **The app:** open **Settings** (⌘,):
   - **Kefas:** paste the token and set the lyrics language (default `nl`).
   - **ProPresenter:** click **Find ProPresenter** and **Use** the one you want, or enter the host
     (`127.0.0.1` for this Mac) and port yourself.
4. Click **Start Bridge** (⌘R) and change slides in ProPresenter. Every new lyric appears in Kefas,
   starting with the first one.

Settings apply at once. When you change them while the bridge runs, the app offers to restart it.

<p align="center">
  <img src="docs/screenshots/settings-propresenter.png" width="440" alt="Settings, ProPresenter tab: host and port, Find ProPresenter with two instances found, and the reconnect settings">
  <img src="docs/screenshots/settings-notes.png" width="440" alt="Settings, Notes tab: send notes for marked slides, the trigger and the notes language">
</p>

## Settings

| Tab | Setting | Default | |
|---|---|---|---|
| Kefas | API token | — | Kept in the Keychain |
| Kefas | Lyrics language | `nl` | Language code sent with every lyric |
| ProPresenter | Host | `127.0.0.1` | The computer running ProPresenter |
| ProPresenter | Port | `55056` | As shown in ProPresenter › Settings › Network |
| ProPresenter | Reconnect attempts | 3 | 1–10, then the bridge stops |
| ProPresenter | Wait between attempts | 5 seconds | 1–60 seconds |
| Notes | Send notes for marked slides | Off | |
| Notes | Trigger | `Current Slide Notes` | |
| Notes | Notes language | `en` | Language code for the notes |
| General | Open at login | Off | Starts quietly in the menu bar |
| General | Start the bridge when the app opens | Off | |

## Translations from slide notes

For bilingual services: put the lyrics on the slide and the translation in the slide notes.

- When the slide text **contains** the trigger, the notes are sent, with the notes language.
- When the slide text **is only** the trigger, the slide counts as empty and nothing is sent.
- Otherwise the slide text is sent, with the lyrics language.

Example: slide text "Geweldige genade" and notes "Amazing grace". With notes on, Kefas gets
"Amazing grace" in `en`.

## How it decides what to send

- Every lyric that differs from the last one sent goes to Kefas, including the first one after
  Start (also when it was already on screen when you pressed Start).
- The same lyric is never sent twice in a row, also not after a reconnect.
- When sending fails, the lyric is tried again with the next slide update.

## Troubleshooting

**Can't connect to ProPresenter**
- Check that Network is on in ProPresenter and that the port matches; it can change after a
  ProPresenter update. **Find ProPresenter** shows the current one.
- Check **System Settings › Privacy & Security › Local Network**: ProPresenter Kefas Bridge must
  be on.

**Kefas errors in the Activity Log**
- `Kefas API error 401: Unauthenticated.`: the token is wrong or expired; paste a new one.
- `Kefas API error 403: blocked by Cloudflare bot protection`: Kefas's Cloudflare rejected the
  request. This app's network stack normally passes it; if it happens anyway, check the token and
  try again later.

## Logs

The Activity Log in the window shows what the bridge does; **Export Log…** (⌘⇧E) saves it.
Every session also writes a detailed log file. **Help › Show Log Files in Finder** opens the
folder:

```
~/Library/Containers/io.github.jopterhorst.ProPresenterKefasBridge/Data/Library/Logs/ProPresenter Kefas Bridge/
```

## Building

Needs Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen                 # once
Scripts/build-app.sh                  # → build/ProPresenter Kefas Bridge.app
Scripts/build-app.sh --zip            # also the release zip
swift test --package-path Packages/BridgeKit
```

**Screenshots:** `Scripts/snapshots.sh` builds a debug copy with demo data (a scripted
ProPresenter and Kefas, a made-up token, its own settings) that photographs its own windows into
`docs/screenshots`. Allow that copy once under **System Settings › Privacy & Security › Screen &
System Audio Recording**; without it the pictures miss the glass.

For development run `xcodegen generate` and open `KefasBridge.xcodeproj`. Launch with
`-forceMaterialFallback` to see the macOS 15 look (no Liquid Glass) on macOS 26.

Signing: without setup the app is signed ad hoc, and macOS asks for Keychain access again after
every rebuild. For a stable signature copy `Config/Local.xcconfig.example` to
`Config/Local.xcconfig` (git-ignored) and fill in your Apple Development team.

## Layout

```
Packages/BridgeKit/Sources/BridgeCore   lyric extraction, stream framing, reconnect rules, settings
Packages/BridgeKit/Sources/BridgeKit    ProPresenter stream, Kefas client, discovery, logs, Keychain, run loop
App/Sources                             SwiftUI: window, menu bar panel, Settings, commands
```

**ProPresenter:** the app reads `GET /v1/status/slide?chunked=true`, a stream of JSON documents
separated by blank lines. ProPresenter sends nothing on it until a slide is shown or changes, so
"connected" means ProPresenter answered `GET /version` (`/v1/version` before ProPresenter 19).

**Kefas:** `POST https://web.kefas.app/api/public/meetings/live/messages` with
`{"content": "...", "language": "nl"}` and the token as Bearer.

## History

Up to 2026.12.0 this was an Electron app for macOS, Windows and Linux; those releases stay
available on the [releases page](https://github.com/jopterhorst/propresenter-kefas-bridge/releases).
From 2026.12.1 it is a native Mac app.

## License

GPL-3.0. See [LICENSE](LICENSE).
