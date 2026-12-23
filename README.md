# nooksi

Native macOS notch control center with four modules: Media, Shelf, Capture, and Agenda. Timers and system audio remain directly accessible through Live Activities and audio controls.

## Premium features

- Priority-based Live Activity carousel with persistent, pausable timers and a local ten-item history
- Optional timer countdown in the macOS menu bar
- Spotify, Apple Music, and browser media controls across sites such as YouTube, Suno, and TikTok, with manual source selection
- Opt-in clipboard history for text, images, and files with sensitive-content filtering and a 25-item limit
- File shelf with Quick Look, sharing, copy/path actions, Finder reveal, and safe ZIP export
- A single black, warm-white and signal-red Signature design, rounded Doto pixel typography, and per-display size profiles
- Read-only macOS calendar integration with Today / Week / Month views, calendar filters, meeting links, and brief reminders 5 / 10 / 15 / 30 minutes before events
- First-run permission onboarding, German and English localization, keyboard navigation, and accessibility fallbacks

## Requirements

- macOS 26+
- Xcode 26 with the macOS 26 SDK
- A personal development signing identity for automation permissions

Open `Nooksi.xcodeproj`, select the `Nooksi` scheme, then build and run. The app is an agent app: use its menu-bar icon to open settings or quit.

## Install once and launch normally

Run the installer once from Terminal:

```sh
./scripts/install.sh
```

It creates a locally signed development build, installs it as `/Applications/nooksi.app`, and launches it. After that, start **nooksi** through Spotlight or Finder instead of Xcode. The app can enable **Start at Login** in its General settings.

macOS privacy permissions are attached to an app's identity and installation path. nooksi uses the dedicated bundle identifier `com.chrisdemir.Nooksi`, so it appears separately from legacy apps and builds. Grant Screen Recording to the installed **nooksi** entry, then restart nooksi. A legacy entry can be removed independently without affecting nooksi.

If Xcode is installed but the command-line tools are still active, select it first:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
xcodebuild -project Nooksi.xcodeproj -scheme Nooksi test
```

The Swift package mirrors the Xcode target and allows core compilation/tests with `swift build` and `swift test`.

## Install from a GitHub release

Download `Nooksi-1.0.0-macOS.zip` from the Releases page, unpack it, and move **nooksi.app** to your Applications folder. The release is a Universal app for Apple Silicon and Intel Macs.

The current personal build is ad-hoc signed and not notarized. On the first launch, Control-click the app in Finder, choose **Open**, then confirm **Open**. If macOS still blocks the app, run this once for the copy you downloaded from this repository:

```sh
xattr -dr com.apple.quarantine "/Applications/nooksi.app"
open "/Applications/nooksi.app"
```

Screen Recording and Automation permissions are local to each Mac. Grant them again on the work Mac when nooksi first requests them.

Maintainers can create a signed and notarized release archive after configuring a Developer ID identity, an Apple notarytool keychain profile, and Sparkle's EdDSA feed values:

```sh
export NOOKSI_SIGNING_IDENTITY="Developer ID Application: …"
export NOOKSI_TEAM_ID="TEAMID"
export NOOKSI_NOTARY_PROFILE="nooksi-notary"
export SPARKLE_FEED_URL="https://example.com/appcast.xml"
export SPARKLE_PUBLIC_ED_KEY="…"
./scripts/package-release.sh
```

Generate the signed Sparkle appcast afterward with `SPARKLE_BIN_PATH=/path/to/Sparkle/bin ./scripts/generate-appcast.sh`.

## Privacy and compatibility

Agenda requests Calendar access only when opened or explicitly connected during onboarding. macOS calls this permission “Full Access”; nooksi only reads events and never creates or edits them. Accounts must be configured in macOS. Event titles and meeting links stay in memory and never enter the activity history, timer storage, or logs. Reminder deduplication stores only a SHA-256 event fingerprint and its start time, with entries expiring after a day. Meeting links are opened only when clicked; supported HTTPS destinations are Google Meet, Zoom, Microsoft Teams and Webex. “Open Calendar” opens Calendar.app without Apple Events.

Doto is bundled locally with the SIL Open Font License in `Nooksi/Resources/Fonts/OFL.txt`; no font service is contacted at runtime. App-owned typography uses the font with roundness 100. Missing glyphs and system-owned controls use native font fallback. All former clock settings migrate to Agenda while preserving activation and order; obsolete visual presets and unused module controls are removed.

All personal state stays local. Clipboard history is disabled until the user opts in; concealed, transient, and known password-manager pasteboard types are ignored. File shelf entries reference their original URLs and never move or delete source files. Global media support uses a dynamically loaded private MediaRemote bridge with Apple Music and Spotify AppleScript fallbacks; macOS updates can require bridge maintenance. Brightness reading is likewise confined to an optional compatibility bridge because macOS has no public observer that exposes the current value. Both bridges fail closed without crashing. Screenshots use the system `screencapture` utility together with the public Screen Recording permission APIs.

Implementation details, API boundaries, and the release test matrix are documented in [docs/PRODUCTION_NOTES.md](docs/PRODUCTION_NOTES.md).
