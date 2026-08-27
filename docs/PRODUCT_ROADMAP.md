# Notch Box product roadmap

## Product baseline — now

- Responsive overlay with media and shelf navigation
- Asynchronous browser discovery that never blocks hover animation
- Background YouTube-tab discovery across browser windows
- Cached tab targeting for play/pause, seek, volume, navigation, and metadata
- MediaRemote plus Apple Events compatibility fallbacks

## 1. Native browser bridge — no extensions

- Require no Safari, Chrome, or third-party browser extension
- Prefer macOS MediaRemote notifications for event-driven global media snapshots
- Use Apple Events only for metadata or controls macOS does not expose
- Discover background YouTube tabs asynchronously and cache the exact browser/window/tab target
- Revalidate only on browser/media notifications, Notch opening, or a user command
- Keep browser automation isolated behind the replaceable `BrowserMediaProvider`

Acceptance: opening the Notch never waits for a tab scan; cached commands react in under 100 ms; commands target the correct tab with multiple YouTube tabs and windows open.

## 2. Reliability and onboarding

- Add a first-run permission/onboarding flow with live status checks
- Surface provider health and actionable recovery instead of an empty media view
- Add structured provider failover, timeouts, cancellation, and compatibility diagnostics
- Cache artwork on disk with size and age limits
- Cover browser restarts, tab moves, sleep/wake, display changes, and network loss

## 3. Product-quality interface

- Finalize visual system, typography, spacing, icons, and motion curves
- Add keyboard navigation, VoiceOver labels, contrast checks, and full Reduce Motion behavior
- Add explicit loading, unavailable, permission-required, and stale-session states
- Complete German and English localization

## 4. Distribution

- Developer ID signing, hardened runtime, notarization, and release archives
- Safe automatic updates and rollback strategy
- Privacy policy and permission explanations
- Crash reporting and opt-in diagnostics without media titles, URLs, or file names

## 5. Release gates

- Automated provider and reducer tests plus browser-automation integration tests
- Manual Safari/Chrome/Brave/Edge matrix with foreground and background playback
- Eight-hour idle test below 1% average CPU with no monotonic memory growth
- Cold start, hover response, and command latency budgets recorded in CI/release notes
- Beta channel before stable release
