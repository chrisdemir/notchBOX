# Notch Box

Native macOS notch overlay for media controls, a temporary file shelf, screenshots, clock, system audio, and event-driven system activities.

## Requirements

- macOS 26+
- Xcode 26 with the macOS 26 SDK
- A personal development signing identity for automation permissions

Open `NotchBox.xcodeproj`, select the `NotchBox` scheme, then build and run. The app is an agent app: use its menu-bar icon to open settings or quit.

## Install once and launch normally

Run the installer once from Terminal:

```sh
./scripts/install.sh
```

It creates a Release build, installs it as `~/Applications/Notch Box.app`, and launches it. After that, start **Notch Box** through Spotlight or Finder instead of Xcode. The app can enable **Start at Login** in its General settings.

macOS privacy permissions are attached to an app's identity and installation path. Grant Screen Recording to the installed Notch Box entry. If an older Xcode build with the same visible name is listed, remove that entry first, launch the installed app once, grant it again, and restart Notch Box.

If Xcode is installed but the command-line tools are still active, select it first:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
xcodebuild -project NotchBox.xcodeproj -scheme NotchBox test
```

The Swift package mirrors the Xcode target and allows core compilation/tests with `swift build` and `swift test`.

## Install from a GitHub release

Download `NotchBox-1.0.0-macOS.zip` from the Releases page, unpack it, and move **Notch Box.app** to your Applications folder. The release is a Universal app for Apple Silicon and Intel Macs.

The current personal build is ad-hoc signed and not notarized. On the first launch, Control-click the app in Finder, choose **Open**, then confirm **Open**. If macOS still blocks the app, run this once for the copy you downloaded from this repository:

```sh
xattr -dr com.apple.quarantine "/Applications/Notch Box.app"
open "/Applications/Notch Box.app"
```

Screen Recording and Automation permissions are local to each Mac. Grant them again on the work Mac when Notch Box first requests them.

Maintainers can create the release archive with:

```sh
./scripts/package-release.sh
```

## Privacy and compatibility

All state stays local. File shelf entries reference their original URLs and never copy, move, or delete source files. Global media support uses a dynamically loaded private MediaRemote bridge with Apple Music and Spotify AppleScript fallbacks; macOS updates can require bridge maintenance. Brightness reading is likewise confined to an optional compatibility bridge because macOS has no public observer that exposes the current value. Both bridges fail closed without crashing. Screenshots use the system `screencapture` utility together with the public Screen Recording permission APIs.

Implementation details, API boundaries, and the release test matrix are documented in [docs/PRODUCTION_NOTES.md](docs/PRODUCTION_NOTES.md).
