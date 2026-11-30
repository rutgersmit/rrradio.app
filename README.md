# rrradio

A native macOS radio streaming app. No Electron, no web view, no banners, no fluff — just a clean, fast app that plays internet radio and stays out of your way. Free.

Port of [rrradio.nl](https://rrradio.nl) for the desktop.

---

## Features

- Stream any internet radio station — MP3, AAC, ICY streams
- Album art fetched automatically for the current song
- Media keys, Control Center, and Touch Bar all work
- AirPlay — send the stream to Sonos (AirPlay 2), HomePod, Apple TV or other AirPlay speakers
- Menu Bar Extra — play/pause and station info without opening the window
- Add, edit, and delete your own stations
- Import preset stations per country, and back up or restore your stations as a file
- Recovers automatically after a network blip
- Keeps playing when the window is closed
- Light and dark mode

## Preset Stations

rrradio comes with curated station presets per country (Netherlands, England, Germany, Belgium, France). Add them via the **⋯** menu in the toolbar → **Import Presets…** and pick the countries you want. Importing only adds stations: ones already in your list (same stream URL) are skipped, and your own stations are never replaced. Afterwards you can add, edit, or remove any station at any time.

## Backing Up Your Stations

Use **⋯ → Export Stations…** to save all stations, including custom images, as a JSON file, and **⋯ → Import from File…** to add them back — for example on another Mac or after reinstalling. Stations that are already in the list are skipped.

Your stations are stored in the app's sandbox container (`~/Library/Containers/nl.rrradio.app`). Updating or reinstalling the app keeps them; `brew uninstall --zap rrradio` deletes them.

## Finding Stream URLs

To add a station, you need its direct stream URL. Good places to find one:

- [radio-browser.info](https://www.radio-browser.info/) — community-maintained directory of stations worldwide
- [streamurl.link](https://streamurl.link/) — find stream URLs for well-known stations

## Installation

With [Homebrew](https://brew.sh):

```bash
brew install --cask rutgersmit/tap/rrradio
```

This adds the [rutgersmit/tap](https://github.com/rutgersmit/homebrew-tap) tap automatically. Update with `brew upgrade --cask rrradio`.

Or download the latest `rrradio-<version>.zip` from [Releases](../../releases), unzip it and drag `rrradio.app` to your Applications folder.

Releases are signed with a Developer ID and notarized by Apple, so the app opens without a Gatekeeper warning. (Releases up to 1.3 weren't notarized: macOS blocks those the first time; allow them via **System Settings → Privacy & Security → Open Anyway**.)

---

## Technical

### Requirements

- macOS 13 Ventura or later
- iOS 17 or later for the iOS version (build from source with Xcode; not distributed)
- Xcode 15+ (to build from source)

### How It Works

Built with SwiftUI and AVFoundation. Song metadata arrives as ICY timed metadata via `AVPlayerItemMetadataOutput`. When a new title comes in, the app queries the iTunes Search API to find album art, fetches it at 1200×1200, and shows it in both the player bar thumbnail and the full-screen artwork modal.

The modal stays open across song changes — the artwork fades out, updates, and fades back in. If no artwork is available, the station's own image is shown as a placeholder.

Now Playing info is handled via `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`, which powers Control Center, Touch Bar, and media key support.

AirPlay uses the system route picker (`AVRoutePickerView`) in the player bar. One long-lived `AVPlayer` is reused across stations, so the chosen speaker stays selected when switching stations or after a reconnect.

Preset stations come from `assets/default-stations/stations.json` in this repository, loaded from GitHub at runtime, so presets can be updated without a new app release.

### Build & Run

```bash
# Quick build and launch
./build.sh

# Or manually
xcodebuild \
  -project rrradio.xcodeproj \
  -scheme rrradio \
  -configuration Release \
  CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="-" \
  DEVELOPMENT_TEAM=""
```

No developer account required: the build is ad-hoc signed. Don't disable signing (`CODE_SIGNING_ALLOWED=NO`): without its entitlements the app isn't sandboxed, reads its settings from a different location and starts with an empty station list.

### Releasing

Push a version tag to `main` and GitHub Actions builds the macOS app and publishes it as a release (see `.github/workflows/release.yml`):

```bash
git checkout main && git pull
git tag 1.3
git push origin 1.3
```

Tags must look like `major.minor` or `major.minor.patch`.

Creating the release on GitHub (*Draft a new release* with a new tag) works too: the workflow then attaches the zip to that release and leaves its notes as they are.

Each release also updates the Homebrew cask (`Casks/rrradio.rb`) in [rutgersmit/homebrew-tap](https://github.com/rutgersmit/homebrew-tap). This needs the secret `HOMEBREW_TAP_TOKEN` in the `homebrew-tap` environment (Settings → Environments): a fine-grained personal access token with *Contents: read and write* on that tap repository only. Limit the environment's deployment branches and tags to the version tag pattern `*.*`, so branch runs can't use the token; a tag ruleset that limits who may create `*.*` tags (or required reviewers on the environment) also guards against tags pushed on unmerged commits. Without the secret the cask update is skipped with a warning.

The tag becomes the app version (`MARKETING_VERSION`); the build number is the workflow run number.

#### Signing and notarization

The release job signs the app with the *Developer ID Application* certificate (hardened runtime, sandboxed), notarizes it with `notarytool` and staples the ticket. It fails if any of this is missing. The secrets live in the `release-signing` environment (Settings → Environments), limited to the `*.*` tag pattern like `homebrew-tap`:

| Secret | Value |
| --- | --- |
| `MACOS_CERT_P12` | The Developer ID Application certificate with its private key, exported as `.p12`, base64-encoded (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_CERT_PASSWORD` | The password chosen when exporting the `.p12` |
| `NOTARY_API_KEY` | App Store Connect API key (`AuthKey_XXXXXXXXXX.p8`), base64-encoded |
| `NOTARY_API_KEY_ID` | The key's ID (the `XXXXXXXXXX` in the file name) |
| `NOTARY_API_ISSUER_ID` | The issuer ID shown above the key list in App Store Connect |

Local builds (`./build.sh`) stay ad-hoc signed and need none of this.

### Project Structure

```text
rrradio/
├── rrradioApp.swift              # App entry, MenuBarExtra, AppDelegate
├── AppColors.swift               # All colours for light/dark mode
├── RemoteConfig.swift            # Preset catalog URLs + URL safety checks
├── Models/
│   └── RadioStation.swift        # Station data model
├── Managers/
│   ├── AudioPlayerManager.swift  # AVPlayer singleton, ICY metadata, artwork fetch
│   ├── NowPlayingManager.swift   # MPNowPlayingInfoCenter + remote command centre
│   ├── CatalogFetcher.swift      # Loads the preset catalog from GitHub
│   └── StationStore.swift        # UserDefaults persistence, preset import, backup export/import
└── Views/
    ├── ContentView.swift          # Root layout, artwork modal
    ├── StationListView.swift      # Responsive station grid, ⋯ import/export menu
    ├── StationCardView.swift      # Individual station card
    ├── PlayerControlsView.swift   # Bottom player bar (incl. AirPlay button) + artwork modal view
    ├── DefaultImportView.swift    # "Import Presets" sheet
    ├── StationImageView.swift     # Async image with local fallback
    ├── AddEditStationView.swift   # Add/edit sheet with image crop
    └── ImageCropView.swift        # Square crop picker
```

### Dependencies

Zero third-party dependencies.

---

## Credits

- App icon generated with [Icon Kitchen](https://icon.kitchen/i/H4sIAAAAAAAAA0WPwQ6CMAyG36VePUgIRrhy8AH0ZjyUrRuLg-FgGkN4d7uBcYdu_dp8-TfDC22gEaoZlK6ddR4q2Kl0YA_Nnx0xl3RipvT1MxAjYc2Afkqo3t7sGYkvkKQw2Dg0wvUMiMftM-CDYIniTaI9SkN9XGz0-ddEzeSGlOuwJirLPCbKYncoKON87MFeW9bkWZGklxbXaMYL5sw6J4ONH7zxrvTOyBjJjVzf1HDtUHB3X76dWEtuCwEAAA)

*Not affiliated with any of the listed stations.*

## License

MIT License. See LICENSE.
