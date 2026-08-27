# MVP acceptance checklist

Run this matrix after installing Xcode 26 and selecting a personal signing team.

## Automated

1. Run the `NotchBox` scheme's full test suite in Debug.
2. Run Analyze with strict concurrency enabled.
3. Archive once to validate the agent-app Info.plist, entitlements, and login-item registration.

## Interaction matrix

- Physical-notch Mac: idle must add no visible black pixels outside the camera housing.
- No-notch Mac/display: set idle height to 0 and verify hover, ⌥⌘N, and file drop still open the overlay.
- Move rapidly across the activation boundary during every transition; the panel must reverse from its current frame without flashing.
- Drop one and multiple files from Finder, across Spaces, from full-screen apps, and with Stage Manager enabled. Drag them back out and confirm source files remain unchanged.
- Verify Quick Look, Open, Reveal in Finder, remove, clear, expiration, and missing-source presentation.
- Test Apple Music and Spotify plus YouTube in Safari, Chrome, Brave, Edge, Firefox, and Arc where installed. Allow the one-time browser Automation prompt. Verify title, channel/artist, browser source, artwork, play/pause, seek, and playlist navigation when the browser exposes those commands. Safari and Chromium browsers additionally provide active-tab title/source fallback when MediaRemote metadata is unavailable. Disconnect the MediaRemote bridge in a debug build and verify Music/Spotify fallback behavior.
  For direct YouTube pause, seek, thumbnail metadata, and per-video volume, enable “Allow JavaScript from Apple Events” in the browser's Developer menu. Without it, Notch Box intentionally falls back to system media commands and tab-title metadata.
- Change volume, mute, and brightness. Native macOS HUD and Notch Box glance should both appear.
- Repeat at 60 Hz and 120 Hz, all available display scaling modes, and with Reduce Motion enabled.
- Restart each Mac and verify its display-specific geometry is retained without overwriting the other Mac.

## Performance

Profile an eight-hour idle run with Instruments. Acceptance requires average CPU below 1%, no continuously active animation/display link, and no monotonic memory growth. Record signposts from the `State`, `MediaRemote`, and drag paths when investigating regressions.
