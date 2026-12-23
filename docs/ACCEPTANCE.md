# MVP acceptance checklist

Run this matrix after installing Xcode 26 and selecting a personal signing team.

## Automated

1. Run the `Nooksi` scheme's full test suite in Debug.
2. Run Analyze with strict concurrency enabled.
3. Archive once to validate the agent-app Info.plist, entitlements, and login-item registration.

## Interaction matrix

- Physical-notch Mac: idle must add no visible black pixels outside the camera housing.
- No-notch Mac/display: set idle height to 0 and verify hover, ⌥⌘N, and file drop still open the overlay.
- Move rapidly across the activation boundary during every transition; the panel must reverse from its current frame without flashing.
- Drop one and multiple files from Finder, across Spaces, from full-screen apps, and with Stage Manager enabled. Drag them back out and confirm source files remain unchanged.
- Verify Quick Look, Open, Reveal in Finder, remove, clear, expiration, and missing-source presentation.
- Enable clipboard history explicitly and verify text, image, and file capture, deduplication, pinning, re-copy, shelf transfer, and the 25-item cap. Concealed/transient password-manager content must never appear.
- Start multiple timers, swipe and use arrow keys between activities, pause/resume/restart/cancel, restart the app, and sleep/wake the Mac. Normal activities must not steal a manually selected card; timer completion and errors may preempt it.
- Enable the menu-bar timer mirror and verify that it performs no periodic updates when disabled or when no timer exists.
- Verify file context actions and ZIP export; no action may alter, move, overwrite, or delete the source.
- Test Apple Music and Spotify plus browser media from YouTube, Suno, TikTok, and another HTML5 audio/video site in Safari, Chrome, Brave, Edge, Firefox, and Arc where installed. Allow the one-time browser Automation prompt. Verify title, channel/artist, browser source, artwork, play/pause, seek, and playlist navigation when the browser exposes those commands. Safari and Chromium browsers additionally provide tab title/source fallback when MediaRemote metadata is unavailable. Disconnect the MediaRemote bridge in a debug build and verify Music/Spotify fallback behavior.
  For direct browser pause, seek, artwork metadata, and per-media volume, enable “Allow JavaScript from Apple Events” in the browser's Developer menu. Without it, nooksi intentionally falls back to system media commands and MediaRemote metadata.
- Change volume, mute, and brightness. Native macOS HUD and nooksi glance should both appear.
- Repeat at 60 Hz and 120 Hz, all available display scaling modes, and with Reduce Motion enabled.
- Restart each Mac and verify its display-specific geometry is retained without overwriting the other Mac.

## Performance

Profile an eight-hour idle run with Instruments. Acceptance requires average CPU below 1%, no continuously active animation/display link, and no monotonic memory growth. Record signposts from the `State`, `MediaRemote`, and drag paths when investigating regressions.

## Agenda / Signature verification — 2026-09-12

- Passed: 77 Swift tests, including settings migration, calendar date boundaries/DST, meeting URL validation, calendar-data persistence exclusion, reminder deduplication, interaction protection, permission revocation, and reader failures.
- Passed: full Debug Xcode test run using a temporary DerivedData directory. Building test bundles inside iCloud Drive can fail signing due to Finder metadata.
- Rendered: Today/Week/Month at 420 and 680 pt, permission/empty states, bundled Doto and Unicode fallback. Narrow Agenda navigation wraps; content scrolls.
- Still requires hands-on acceptance: real EventKit permission and synced iCloud/Google/Exchange accounts, automatic hint delivery through sleep/wake, VoiceOver and keyboard-only navigation, physical/external display combinations, and the sustained CPU/memory profile above. Fixture tests and short process samples do not replace these checks.
