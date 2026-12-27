# nooksi

Native macOS island for Macs with and without a camera housing. At rest it is as tall as the menu bar and shows what is playing, the next event, or the time and weather. Touching it reveals play/pause, staying on it opens media, shelf, capture, and agenda.

## Premium features

- Priority-based Live Activity carousel with persistent, pausable timers and a local ten-item history
- Capture and timer one click away in the open island; a right click on the camera offers the other kinds of capture
- A running timer shows its remaining time in the closed island while nothing plays, and ends with a sound that can be switched off
- Optional timer countdown in the macOS menu bar
- Media controls for whatever macOS reports as now playing, in any browser or player, without browser settings
- System volume by slider or by scrolling over the island; the display for volume and brightness is left to macOS
- On a Mac with a camera housing the closed island only continues it to the left and right, for example with a waveform and play/pause, and never reaches below it. Sides and mode are chosen in the settings
- Optional weather for the approximate location
- Opt-in clipboard history for text, images, and files with sensitive-content filtering and a 25-item limit, opened directly with ⌃⌥V
- The preview after a capture can be dragged into another app or copied
- File shelf with Quick Look, sharing, copy/path actions, Finder reveal, and safe ZIP export
- The open island takes on the slowly moving colours of the current cover; cover, title and bars glide between the closed and open state
- Overview with player, date, weather and the next two events; height of the calendar follows its content
- While a window fills the screen, for example a video, the closed island stays black and empty and shows no notices. The shortcut and a file dragged to the top edge still open it
- Optionally the closed island gets narrower where the menus of the active app would run below it. This needs the Accessibility permission; only the positions of the menus are read
- Play/pause and next can be clicked on the closed island without opening it
- Menu bar icons that would sit under the island move to its left (can be switched off)
- Read-only macOS calendar integration with week and month views, calendar filters, meeting links, and brief reminders 5 / 10 / 15 / 30 minutes before events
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

It makes a release build with `scripts/build-app.sh` (the Command Line Tools are enough), quits a running nooksi, installs the new version as `/Applications/nooksi.app`, and launches it. The previous version is kept as one archive in `~/Library/Application Support/Nooksi/Backup`. The build is signed with a development certificate if the keychain has one. Without one it is signed ad hoc, and macOS may ask for permissions again after each update. After that, start **nooksi** through Spotlight or Finder instead of Xcode. The app can enable **Start at Login** in its General settings.

macOS privacy permissions are attached to an app's identity and installation path. nooksi uses the dedicated bundle identifier `com.chrisdemir.Nooksi`, so it appears separately from legacy apps and builds. Grant Screen Recording to the installed **nooksi** entry, then restart nooksi. A legacy entry can be removed independently without affecting nooksi.

If Xcode is installed but the command-line tools are still active, select it first:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
xcodebuild -project Nooksi.xcodeproj -scheme Nooksi test
```

The Swift package mirrors the Xcode target and allows core compilation/tests with `swift build` and `swift test`.

## Install from a GitHub release

Download `Nooksi-1.2.0-macOS.zip` from the Releases page, unpack it, and move **nooksi.app** to your Applications folder. The release is a Universal app for Apple Silicon and Intel Macs.

The current personal build is ad-hoc signed and not notarized. macOS blocks the first launch: open the app once, dismiss the message, then choose **Open Anyway** under **System Settings › Privacy & Security**. If macOS still blocks the app, run this once for the copy you downloaded from this repository:

```sh
xattr -dr com.apple.quarantine "/Applications/nooksi.app"
open "/Applications/nooksi.app"
```

Screen Recording and Automation permissions are local to each Mac. Grant them again on the work Mac when nooksi first requests them.

## Updates

Release builds look for updates once a day with [Sparkle](https://sparkle-project.org) and announce them in the island and in the menu of the menu bar icon. One click installs the new version. Under **Settings › About nooksi** updates can also be installed without asking, or the search can be switched off. Version 1.1.0 and older have no updater; the first version with it has to be installed by hand once.

Only a published GitHub release reaches users, never a branch, a commit or a pre-release. Builds made with `scripts/install.sh` never update themselves.

### Publish a release

Once per maintainer, create the key that signs updates. Its private half stays in the login keychain; back it up, because installed copies accept no other key. Commit the public half in `scripts/sparkle-public-key.txt`.

```sh
./scripts/setup-updates.sh
```

For each release:

1. Raise `CFBundleShortVersionString` and `CFBundleVersion` in `Nooksi/Info.plist`. Sparkle compares `CFBundleVersion`.
2. Optionally write the release notes shown in the update window to `docs/releases/<version>.md`.
3. Run `./scripts/package-release.sh`.
4. Create the GitHub release `v<version>` as the latest release and attach both files from `dist`: the archive and `appcast.xml`. A latest release without `appcast.xml` breaks the update check until it is added.

Without further settings the app is signed ad hoc, and macOS may ask for its permissions again after each update. With an Apple Developer ID the script notarizes the app, which avoids that and the blocked first launch:

```sh
export NOOKSI_SIGNING_IDENTITY="Developer ID Application: …"
export NOOKSI_TEAM_ID="TEAMID"
export NOOKSI_NOTARY_PROFILE="nooksi-notary"
```

## Privacy and compatibility

Agenda requests Calendar access only when opened or explicitly connected during onboarding. macOS calls this permission “Full Access”; nooksi only reads events and never creates or edits them. Accounts must be configured in macOS. Event titles and meeting links stay in memory and never enter the activity history, timer storage, or logs. Reminder deduplication stores only a SHA-256 event fingerprint and its start time, with entries expiring after a day. Meeting links are opened only when clicked; supported HTTPS destinations are Google Meet, Zoom, Microsoft Teams and Webex. “Open Calendar” opens Calendar.app without Apple Events.

Weather is requested from Open-Meteo every 30 minutes. Only the location rounded to one decimal place (about 10 km) is transmitted. It can be switched off, and without location permission it stays hidden.

Release builds ask GitHub for new versions once a day. This can be switched off, too.

All other personal state stays local. Clipboard history is disabled until the user opts in; concealed, transient, auto-generated, and known password-manager pasteboard types are ignored. Apple's Passwords app copies plain text without any such type, so everything copied while a known password manager is in front is ignored too, as are passwords in the form Apple suggests. File shelf entries reference their original URLs and never move or delete source files. Global media support uses a small helper (`MediaBridge/`) that runs inside the system `perl`, because macOS no longer lets ordinary apps read the private MediaRemote framework. macOS updates can break it; nooksi then falls back to AppleScript for browsers, Apple Music and Spotify. It fails closed without crashing. Screenshots use the system `screencapture` utility together with the public Screen Recording permission APIs.

Implementation details, API boundaries, and the release test matrix are documented in [docs/PRODUCTION_NOTES.md](docs/PRODUCTION_NOTES.md).
