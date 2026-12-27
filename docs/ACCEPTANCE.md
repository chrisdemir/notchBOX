# MVP acceptance checklist

Run this matrix after installing Xcode 26 and selecting a personal signing team.

## Automated

1. Run the `Nooksi` scheme's full test suite in Debug.
2. Run Analyze with strict concurrency enabled.
3. Archive once to validate the agent-app Info.plist, entitlements, and login-item registration.

## Interaction matrix

- Physical-notch Mac: idle continues the camera housing to the left and right only, never below it, and adds nothing while there is nothing to show.
- No-notch Mac/display: set idle height to 0 and verify hover, ⌥⌘N, and file drop still open the overlay.
- Move rapidly across the activation boundary during every transition; the panel must reverse from its current frame without flashing.
- Play a full-screen video in Safari, Chrome, and a native player: the closed island is black and empty, shows no notices, and its content fades back in afterwards without the island itself moving. The shortcut and a dragged file still open it, resting at the top edge does not. A zoomed window must keep its content.
- No-notch Mac with “Make room for app menus”: switch between Finder and an app with many menus (Chrome). The last menu stays readable and clickable, the right edge of the island does not move, and without the permission nothing changes.
- Drop one and multiple files from Finder, across Spaces, from full-screen apps, and with Stage Manager enabled. Drag them back out and confirm source files remain unchanged.
- Verify Quick Look, Open, Reveal in Finder, remove, clear, expiration, and missing-source presentation.
- Enable clipboard history explicitly and verify text, image, and file capture, deduplication, pinning, re-copy, shelf transfer, and the 25-item cap. Concealed/transient password-manager content must never appear.
- Start multiple timers, swipe and use arrow keys between activities, pause/resume/restart/cancel, restart the app, and sleep/wake the Mac. Normal activities must not steal a manually selected card; timer completion and errors may preempt it.
- Click the camera in the open island: the default capture starts at once, Esc cancels it, and the start page stays the same. A right click offers all kinds. Drag the preview into another app and copy it.
- Let a timer end while the island is closed, open, and during a full-screen film: one sound each time, none when it is switched off. While nothing plays the closed island counts down.
- ⌃⌥V opens the clipboard history and closes it again; an occupied shortcut is reported in the settings.
- Enable the menu-bar timer mirror and verify that it performs no periodic updates when disabled or when no timer exists.
- Verify file context actions and ZIP export; no action may alter, move, overwrite, or delete the source.
- Test Apple Music and Spotify plus browser media from YouTube, Suno, TikTok, and another HTML5 audio/video site in Safari, Chrome, Brave, Edge, Firefox, and Arc where installed. Allow the one-time browser Automation prompt. Verify title, channel/artist, browser source, artwork, play/pause, seek, and playlist navigation when the browser exposes those commands. Safari and Chromium browsers additionally provide tab title/source fallback when MediaRemote metadata is unavailable. Disconnect the MediaRemote bridge in a debug build and verify Music/Spotify fallback behavior.
  No browser setting is needed. “Allow JavaScript from Apple Events” only matters for the AppleScript fallback when the media helper is unavailable.
- Change volume, mute, and brightness. Only the native macOS HUD appears.
- Repeat at 60 Hz and 120 Hz, all available display scaling modes, and with Reduce Motion enabled.
- Restart each Mac and verify its display-specific geometry is retained without overwriting the other Mac.

## Performance

Profile an eight-hour idle run with Instruments. Acceptance requires average CPU below 1%, no continuously active animation/display link, and no monotonic memory growth. Record signposts from the `State`, `MediaRemote`, and drag paths when investigating regressions.

## Agenda / Signature verification — 2026-09-12

- Passed: 77 Swift tests, including settings migration, calendar date boundaries/DST, meeting URL validation, calendar-data persistence exclusion, reminder deduplication, interaction protection, permission revocation, and reader failures.
- Passed: full Debug Xcode test run using a temporary DerivedData directory. Building test bundles inside iCloud Drive can fail signing due to Finder metadata.
- Rendered: Today/Week/Month at 420 and 680 pt, permission/empty states. Narrow Agenda navigation wraps; content scrolls.
- Still requires hands-on acceptance: real EventKit permission and synced iCloud/Google/Exchange accounts, automatic hint delivery through sleep/wake, VoiceOver and keyboard-only navigation, physical/external display combinations, and the sustained CPU/memory profile above. Fixture tests and short process samples do not replace these checks.
