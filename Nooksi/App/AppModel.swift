import AppKit
import Combine
import Foundation
import OSLog
import UniformTypeIdentifiers

enum GlobalHotKeyStatus: Equatable, Sendable {
    case checking
    case active
    case conflict
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state: NotchState = .idle
    @Published private(set) var media: MediaSnapshot = .empty
    @Published private(set) var mediaPausedSince: Date?
    @Published private(set) var hasCompletedInitialMediaLookup = false
    @Published private(set) var isPointerInside = false
    @Published private(set) var currentDisplayHasPhysicalNotch = false
    /// What stands beside the camera housing right now.
    @Published private(set) var notchAccessories = NotchAccessories.empty
    @Published private(set) var currentNotchSize = CGSize(width: 320, height: 30)
    @Published private(set) var currentScreenSize = CGSize(width: 1440, height: 900)
    @Published private(set) var currentDisplayScale: CGFloat = 2
    @Published private(set) var systemVolume: Double = 0
    @Published private(set) var systemAudio: SystemAudioSnapshot = .unavailable
    @Published private(set) var lastScreenshot: URL?
    @Published private(set) var screenshotError: String?
    @Published private(set) var isOverlayHiddenForCapture = false
    /// What the closed island gives up on its left for the menus of the active app.
    @Published private(set) var menuInset: CGFloat = 0
    @Published private(set) var isAccessibilityTrusted = false
    /// The closed island stays black and empty while a window fills the screen.
    @Published private(set) var isFullScreen = false
    @Published private(set) var isFileDragActive = false
    @Published private(set) var isPinned = false
    /// Second page of the shelf.
    @Published var showsClipboard = false
    @Published private(set) var globalHotKeyStatus = GlobalHotKeyStatus.checking
    @Published private(set) var hasClipboardHotKeyConflict = false
    /// Shown in the navigation row and in the closed island.
    @Published private(set) var currentTimer: ActivityDescriptor?

    /// Replaced in tests, which stay silent.
    var playTimerSound: () -> Void = { NSSound(named: "Glass")?.play() }

    var onOnboardingRequested: (() -> Void)?
    /// SwiftUI only opens the settings scene from within a view.
    var openSettingsAction: (() -> Void)?

    let settings: AppSettingsStore
    let shelf: ShelfStore
    let clipboard: ClipboardStore
    let activities: ActivityCenter
    let calendar: CalendarService
    let weather: WeatherService
    let agendaDay = AgendaDay()
    let mediaHub = MediaProviderHub()
    let systemMonitor = SystemActivityMonitor()
    let screenshotMonitor = ScreenshotMonitor()
    let screenshotCaptureService = ScreenshotCaptureService()
    let updateController = UpdateController()

    private var reducer = NotchStateReducer()
    private var hoverOpenTask: Task<Void, Never>?
    private var isPointerOnControls = false
    private var hoverExitTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var dragExitTask: Task<Void, Never>?
    private var dropConfirmationTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var visibleMediaRefreshTask: Task<Void, Never>?
    private var mediaExpirationTask: Task<Void, Never>?
    private var initialMediaLookupTask: Task<Void, Never>?
    private var activityTickTask: Task<Void, Never>?
    private var mediaSession = MediaSessionPresentation()
    private var cancellables: Set<AnyCancellable> = []
    private var timerObserver: AnyCancellable?
    private let logger = Logger(subsystem: "com.chrisdemir.Nooksi", category: "State")

    init(defaults: UserDefaults = .standard, calendar: CalendarService? = nil, clipboard: ClipboardStore? = nil) {
        settings = AppSettingsStore(defaults: defaults)
        shelf = ShelfStore(defaults: defaults)
        self.clipboard = clipboard ?? ClipboardStore(defaults: defaults)
        activities = ActivityCenter(defaults: defaults)
        self.calendar = calendar ?? CalendarService(defaults: defaults)
        weather = WeatherService(defaults: defaults)
        activities.onTimerFinished = { [weak self] _ in
            // Also during a film, where the island itself stays black.
            if self?.settings.playsTimerSound == true { self?.playTimerSound() }
        }
        timerObserver = activities.$active.map(ActivityCenter.currentTimer).removeDuplicates().sink { [weak self] timer in
            self?.currentTimer = timer
            self?.updateNotchAccessories()
        }
    }

    /// Size of the visible island. Drawing and hit testing share this value.
    var geometry: NotchGeometry {
        NotchGeometry.resolve(
            state: state,
            isHovering: isPointerInside,
            hasPhysicalNotch: currentDisplayHasPhysicalNotch,
            notchSize: currentNotchSize,
            settings: settings.displaySettings,
            accessories: notchAccessories,
            menuInset: menuInset,
            shelfRows: shelfRows,
            agendaHeight: agendaHeight,
            screenSize: currentScreenSize
        )
    }

    private var shelfRows: Int {
        let (count, columns) = showsClipboard && !isFileDragActive
            ? (clipboard.entries.count, IslandLayout.clipboardColumns) : (shelf.items.count, IslandLayout.shelfColumns)
        return (count + columns - 1) / columns
    }

    private var agendaHeight: CGFloat {
        guard state == .expanded(.agenda) else { return AgendaLayout.maximumHeight }
        guard calendar.access == .available, !calendar.loadFailed else { return AgendaLayout.messageHeight }
        return AgendaLayout.height(
            isMonth: settings.agenda.range == .month,
            eventCount: AgendaLogic.events(calendar.events, on: agendaDay.date).count,
            weeks: AgendaLogic.weeks(ofMonthContaining: agendaDay.date)
        )
    }

    /// Titles need room; the growth under the pointer does not count.
    var showsIdleDetails: Bool { currentNotchSize.width - menuInset >= IdleIslandView.detailWidth }

    func updateMenus(end: CGFloat, isTrusted: Bool) {
        if isAccessibilityTrusted != isTrusted { isAccessibilityTrusted = isTrusted }
        let inset = currentDisplayHasPhysicalNotch ? 0
            : NotchGeometry.menuInset(menusEnd: end, notchWidth: currentNotchSize.width, screenWidth: currentScreenSize.width)
        if menuInset != inset { menuInset = inset }
    }

    func setFullScreen(_ active: Bool) {
        guard isFullScreen != active else { return }
        isFullScreen = active
        send(.fullScreenChanged(active))
    }

    func updateDisplay(hasPhysicalNotch: Bool, notchSize: CGSize, screenSize: CGSize, scale: CGFloat) {
        if currentDisplayHasPhysicalNotch != hasPhysicalNotch { currentDisplayHasPhysicalNotch = hasPhysicalNotch }
        if currentNotchSize != notchSize { currentNotchSize = notchSize }
        if currentScreenSize != screenSize { currentScreenSize = screenSize }
        if currentDisplayScale != scale { currentDisplayScale = scale }
        updateNotchAccessories()
    }

    /// Without anything to show, a side gives its room back to the menu bar.
    func updateNotchAccessories(now: Date = Date()) {
        var result = NotchAccessories.empty
        if currentDisplayHasPhysicalNotch {
            let hasMedia = !media.title.isEmpty && isModuleEnabled(.media)
                && AmbientNotchResolver.isRecent(media, pausedSince: mediaPausedSince, now: now)
            let hasEvent = isModuleEnabled(.agenda) && AmbientNotchResolver.nextEvent(calendar.events, now: now) != nil
            func resolve(_ accessory: NotchAccessory) -> NotchAccessory {
                accessory.isAvailable(hasMedia: hasMedia, hasEvent: hasEvent, hasWeather: weather.current != nil, hasTimer: currentTimer != nil) ? accessory : .none
            }
            let chosen = settings.displaySettings.notchAccessories
            result = .init(leading: resolve(chosen.leading), trailing: resolve(chosen.trailing))
            if currentTimer != nil, !(hasMedia && media.isPlaying), result.leading != .timer { result.trailing = .timer }
        }
        if notchAccessories != result { notchAccessories = result }
    }

    func start() {
        weather.configure(enabled: settings.weather.isEnabled)
        if settings.hasCompletedOnboarding { weather.requestAccess() }
        settings.$weather.dropFirst().removeDuplicates().sink { [weak self] value in
            Task { @MainActor in
                self?.weather.configure(enabled: value.isEnabled)
                self?.weather.requestAccess()
            }
        }.store(in: &cancellables)
        settings.$hasCompletedOnboarding.dropFirst().filter { $0 }.sink { [weak self] _ in
            Task { @MainActor in self?.weather.requestAccess() }
        }.store(in: &cancellables)
        // The island height depends on the number of shelf items.
        for change in [agendaDay.objectWillChange.eraseToAnyPublisher(), calendar.objectWillChange.eraseToAnyPublisher()] {
            change.sink { [weak self] _ in
                if self?.state == .expanded(.agenda) { self?.objectWillChange.send() }
            }.store(in: &cancellables)
        }
        for change in [calendar.objectWillChange.eraseToAnyPublisher(), weather.objectWillChange.eraseToAnyPublisher()] {
            change.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.updateNotchAccessories() }.store(in: &cancellables)
        }
        clipboard.$entries.dropFirst().receive(on: RunLoop.main).sink { [weak self] _ in
            if self?.showsClipboard == true { self?.objectWillChange.send() }
        }.store(in: &cancellables)
        shelf.$items.dropFirst().sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        calendar.onReminder = { [weak self] event in
            guard let self, self.reducer.canCloseAutomatically,
                  !self.activities.active.contains(where: { $0.priority == .critical }) else { return false }
            switch self.state {
            case .expanded, .glance: return false
            default: break
            }
            let now = Date()
            let activity = ActivityDescriptor(id: "calendar." + event.announcementKey, kind: .calendar, priority: .system,
                title: event.title, subtitle: event.start.formatted(date: .omitted, time: .shortened), symbol: "calendar",
                actions: event.meetingURL == nil ? [.openCalendar, .dismiss] : [.joinMeeting, .openCalendar, .dismiss], createdAt: now, updatedAt: now, expiresAt: now.addingTimeInterval(6))
            self.activities.upsert(activity, requestPresentation: true)
            return true
        }
        calendar.configure(settings.agenda, enabled: settings.module(.agenda).isEnabled)
        calendar.start()
        settings.$agenda.dropFirst().sink { [weak self] value in
            Task { @MainActor in guard let self else { return }; self.calendar.configure(value, enabled: self.settings.module(.agenda).isEnabled) }
        }.store(in: &cancellables)
        reducer = NotchStateReducer(
            selectedModule: availablePreferredModule
        )
        reducer.setAvailableModules(NotchModule.allCases.filter { isModuleEnabled($0) })
        settings.$preferredModule.dropFirst().sink { [weak self] _ in
            Task { @MainActor in guard let self else { return }; self.reducer.setPreferredModule(self.availablePreferredModule) }
        }.store(in: &cancellables)
        settings.$shelfRetention.dropFirst().sink { [weak self] policy in
            Task { @MainActor in self?.shelf.apply(policy: policy) }
        }.store(in: &cancellables)
        settings.$autoCollectScreenshots.dropFirst().sink { [weak self] enabled in
            Task { @MainActor in
                if enabled { self?.screenshotMonitor.start() }
                else { self?.screenshotMonitor.stop() }
            }
        }.store(in: &cancellables)
        settings.$clipboardHistoryEnabled.dropFirst().sink { [weak self] enabled in
            Task { @MainActor in self?.clipboard.setMonitoring(enabled) }
        }.store(in: &cancellables)
        settings.$modules.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.calendar.configure(self.settings.agenda, enabled: self.settings.module(.agenda).isEnabled)
                self.reducer.setAvailableModules(NotchModule.allCases.filter { self.isModuleEnabled($0) })
                if case .expanded(let module) = self.state, !self.isModuleEnabled(module) {
                    self.send(.selectModule(self.availablePreferredModule))
                }
            }
        }.store(in: &cancellables)
        shelf.load(policy: settings.shelfRetention)
        clipboard.setMonitoring(settings.clipboardHistoryEnabled)
        clipboard.onEntryCaptured = { [weak self] entry in
            guard let self, self.settings.showsClipboardFeedback else { return }
            self.presentClipboardFeedback(for: entry)
        }
        activities.onPresentationRequested = { [weak self] activity in
            guard let self else { return }
            self.send(.activity(activity))
            self.ensureActivityTicker()
        }
        screenshotMonitor.onScreenshot = { [weak self] url in
            guard let self else { return }
            let count = self.shelf.add(
                urls: [url],
                policy: self.settings.shelfRetention,
                expiresAt: Date().addingTimeInterval(300)
            )
            if count > 0 {
                let activity = ActivityDescriptor.screenshot(title: String(localized: "Screenshot übernommen"))
                self.activities.upsert(activity)
                self.send(.activity(activity))
                self.ensureActivityTicker()
            }
        }
        if settings.autoCollectScreenshots { screenshotMonitor.start() }
        updateController.onUpdateFound = { [weak self] version in
            guard let self else { return }
            let activity = ActivityDescriptor.update(version: version)
            self.activities.upsert(activity)
            self.send(.activity(activity))
            self.ensureActivityTicker()
        }
        updateController.start()
        mediaHub.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.receiveMediaSnapshot(snapshot)
        }
        systemMonitor.onActivity = { [weak self] activity in
            guard let self else { return }
            self.activities.upsert(activity)
            self.ensureActivityTicker()
            if self.settings.audio.showsSystemStatus {
                self.send(.activity(activity))
            }
        }
        systemMonitor.onAudioSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.systemAudio = snapshot
            self.systemVolume = snapshot.volume
        }
        mediaHub.start(); systemMonitor.start()
        hasCompletedInitialMediaLookup = false
        initialMediaLookupTask?.cancel()
        initialMediaLookupTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.hasCompletedInitialMediaLookup = true
        }
        ensureActivityTicker()
        systemAudio = systemMonitor.currentAudioSnapshot()
        systemVolume = systemAudio.volume
        expiryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self else { return }
                self.shelf.expire(policy: self.settings.shelfRetention)
            }
        }
    }

    func updateGlobalHotKeyStatus(_ status: OSStatus) {
        globalHotKeyStatus = status == noErr ? .active : .conflict
    }

    func updateClipboardHotKeyStatus(_ status: OSStatus) {
        hasClipboardHotKeyConflict = status != noErr
    }

    /// The shortcut opens the clipboard history and closes it again.
    func toggleClipboard() {
        guard settings.module(.files).isEnabled, !isFileDragActive else { return }
        if state == .expanded(.shelf), showsClipboard {
            send(.dismiss)
        } else {
            showsClipboard = true
            send(.openExpanded(.shelf))
        }
    }

    func stop() {
        calendar.stop()
        weather.stop()
        hoverOpenTask?.cancel()
        hoverExitTask?.cancel()
        closeTask?.cancel()
        dragExitTask?.cancel()
        dropConfirmationTask?.cancel()
        expiryTask?.cancel()
        visibleMediaRefreshTask?.cancel()
        visibleMediaRefreshTask = nil
        mediaExpirationTask?.cancel()
        mediaExpirationTask = nil
        initialMediaLookupTask?.cancel()
        initialMediaLookupTask = nil
        activityTickTask?.cancel()
        activityTickTask = nil
        cancellables.removeAll()
        mediaHub.stop()
        systemMonitor.stop()
        screenshotMonitor.stop()
        clipboard.stop()
        clipboard.onEntryCaptured = nil
    }

    func send(_ event: NotchEvent) {
        if case .dragChanged(let active) = event {
            handleDragChanged(active)
            return
        }
        if case .hoverChanged(true) = event {
            hoverExitTask?.cancel()
            hoverOpenTask?.cancel()
            closeTask?.cancel()
            guard settings.hoverEnabled else { return }
            mediaHub.refresh()
            reducer.reduce(event); publish()
            restartDwell()
            return
        }
        if case .hoverChanged(false) = event {
            hoverOpenTask?.cancel()
            hoverExitTask?.cancel()
            hoverExitTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                self.finishHoverExit()
            }
            return
        }
        if case .selectModule(.media) = event { mediaHub.refresh() }
        if case .openExpanded(.media) = event { mediaHub.refresh() }
        if case .selectModule(let module) = event { settings.preferredModule = module }
        if case .openExpanded(let module) = event { settings.preferredModule = module }
        if case .filesDropped = event {
            dragExitTask?.cancel()
            dragExitTask = nil
            isFileDragActive = false
        }
        if case .interactionChanged(true) = event { closeTask?.cancel() }
        let old = state
        reducer.reduce(event); publish()
        if old != state { logger.debug("State changed: \(self.stateLogLabel, privacy: .public)") }
        scheduleCloseIfNeeded()
        if case .filesDropped = event { scheduleDropConfirmation() }
    }

    /// Resting on the island opens it, except on its playback buttons.
    private func restartDwell() {
        hoverOpenTask?.cancel()
        guard settings.hoverEnabled, reducer.isHovering, !isPointerOnControls else { return }
        if case .expanded = state { return }
        hoverOpenTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.settings.hoverDelay))
            guard !Task.isCancelled else { return }
            self.send(.hoverDelayElapsed)
        }
    }

    func setPointerOnControls(_ onControls: Bool) {
        guard isPointerOnControls != onControls else { return }
        isPointerOnControls = onControls
        restartDwell()
    }

    /// Width of the playback buttons in the closed island, zero without media.
    var idleControlsWidth: CGFloat {
        guard state == .idle else { return 0 }
        if currentDisplayHasPhysicalNotch { return Self.controlsWidth(of: notchAccessories.trailing) }
        guard case .media = IdleIslandView.content(model: self, now: Date()) else { return 0 }
        let count: CGFloat = showsIdleDetails ? 2 : 1
        return CGFloat(settings.displaySettings.shoulderWidth) + NotchGeometry.idleControlInset
            + count * NotchGeometry.idleControlWidth
    }

    /// The same left of a camera housing.
    var idleLeadingControlsWidth: CGFloat {
        state == .idle && currentDisplayHasPhysicalNotch ? Self.controlsWidth(of: notchAccessories.leading) : 0
    }

    private static func controlsWidth(of accessory: NotchAccessory) -> CGFloat {
        accessory.isControl ? NotchGeometry.housingShoulder + accessory.width : 0
    }

    func addFiles(_ urls: [URL]) {
        let count = shelf.add(urls: urls, policy: settings.shelfRetention)
        if count > 0 {
            let activity = ActivityDescriptor.shelf(count: count)
            activities.upsert(activity)
            ensureActivityTicker()
            send(.filesDropped(count))
        }
        else { send(.dragChanged(false)) }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.begin { [weak self] response in
            guard response == .OK else { return }
            Task { @MainActor in self?.addFiles(panel.urls) }
        }
    }

    func mediaCommand(_ command: MediaCommand) {
        let now = Date()
        mediaSession.send(command, now: now)
        publishMediaPresentation()
        scheduleMediaExpiration(now: now)
        mediaHub.send(command)
    }
    func openMediaDestination(_ destination: MediaLaunchDestination) {
        let applicationURL = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: destination.bundleIdentifier
        )
        NSWorkspace.shared.open(applicationURL ?? destination.webURL)
    }

    func searchYouTube(_ query: String) {
        NSWorkspace.shared.open(MediaLaunchDestination.youtubeURL(query: query))
    }

    /// Scrolling over the island. Returns false where scrolling has another meaning.
    func adjustVolume(by step: Double) -> Bool {
        switch state {
        case .idle, .expanded(.media): break
        default: return false
        }
        guard systemAudio.canSetVolume else { return false }
        if step > 0, systemAudio.isMuted { toggleSystemMute() }
        setSystemVolume(min(max(systemVolume + step, 0), 1))
        restartDwell()
        return true
    }

    func setSystemVolume(_ value: Double) {
        if systemMonitor.setVolume(value) {
            systemVolume = value
            systemAudio = systemMonitor.currentAudioSnapshot()
        } else {
            systemAudio = systemMonitor.currentAudioSnapshot()
            systemVolume = systemAudio.volume
        }
    }

    func toggleSystemMute() {
        _ = systemMonitor.setMuted(!systemAudio.isMuted)
        systemAudio = systemMonitor.currentAudioSnapshot()
        systemVolume = systemAudio.volume
    }

    func selectAudioOutput(_ id: UInt32) {
        _ = systemMonitor.selectOutputDevice(id)
        systemAudio = systemMonitor.currentAudioSnapshot()
        systemVolume = systemAudio.volume
    }

    var audioOutputDevices: [AudioOutputDevice] { systemMonitor.outputDevices() }

    func receiveMediaSnapshot(_ snapshot: MediaSnapshot, now: Date = Date()) {
        mediaSession.receive(snapshot, now: now)
        publishMediaPresentation()
        scheduleMediaExpiration(now: now)
    }

    private func publishMediaPresentation() {
        let snapshot = mediaSession.snapshot
        // Players repeat identical data; avoid redrawing for it.
        if media != snapshot { media = snapshot }
        if mediaPausedSince != mediaSession.pausedSince { mediaPausedSince = mediaSession.pausedSince }
        updateNotchAccessories()

        if snapshot.title.isEmpty {
            activities.remove(id: "media.current")
        } else {
            activities.upsert(.media(
                title: snapshot.title,
                subtitle: [snapshot.artist, snapshot.source].filter { !$0.isEmpty }.joined(separator: " · "),
                isPlaying: snapshot.isPlaying,
                progress: snapshot.duration > 0 ? snapshot.progress : nil
            ))
        }
    }

    private func scheduleMediaExpiration(now: Date = Date()) {
        mediaExpirationTask?.cancel()
        mediaExpirationTask = nil
        guard let deadline = mediaSession.expirationDate else { return }

        mediaExpirationTask = Task { [weak self] in
            let delay = max(0, deadline.timeIntervalSinceNow)
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            guard !Task.isCancelled, let self else { return }
            self.mediaExpirationTask = nil
            self.mediaSession.expire(at: Date())
            self.publishMediaPresentation()
            self.scheduleMediaExpiration()
        }
    }

    func captureScreenshot(_ mode: ScreenshotCaptureMode) {
        // A second click must not start a second selection.
        guard settings.module(.screenshots).isEnabled, !isOverlayHiddenForCapture else { return }
        screenshotError = nil
        isOverlayHiddenForCapture = true
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(180))
            do {
                let url = try await self.screenshotCaptureService.capture(mode: mode, settings: self.settings.screenshots)
                self.isOverlayHiddenForCapture = false
                guard let url else { return }
                try? await Task.sleep(for: .milliseconds(80))
                self.presentCapture(url)
            } catch {
                self.isOverlayHiddenForCapture = false
                self.screenshotError = error.localizedDescription
                let activity = ActivityDescriptor.error(title: String(localized: "Screenshot fehlgeschlagen"), subtitle: error.localizedDescription)
                self.activities.upsert(activity)
                self.send(.activity(activity))
            }
        }
    }

    func presentCapture(_ url: URL) {
        lastScreenshot = url
        if settings.screenshots.addToShelf {
            let expiry = Date().addingTimeInterval(settings.screenshots.cleanupInterval)
            _ = shelf.add(urls: [url], policy: settings.shelfRetention, expiresAt: expiry)
        }
        activities.upsert(.screenshot())
        ensureActivityTicker()
        send(.capturePresented)
    }

    @discardableResult
    func startTimer(minutes: Double) -> String? {
        let id = activities.startTimer(duration: minutes * 60)
        ensureActivityTicker()
        return id
    }

    func toggleTimer(_ id: String) {
        activities.toggleTimer(id: id)
        ensureActivityTicker()
    }

    func restartTimer(_ id: String) {
        activities.restartTimer(id: id)
        ensureActivityTicker()
    }

    func cancelTimer(_ id: String) {
        activities.cancelTimer(id: id)
    }

    func requestOnboarding() { onOnboardingRequested?() }

    func performActivityAction(_ action: ActivityAction, activity: ActivityDescriptor) {
        switch action {
        case .openCalendar: calendar.openCalendar()
        case .joinMeeting:
            if let event = calendar.events.first(where: { "calendar." + $0.announcementKey == activity.id }), let url = event.meetingURL { NSWorkspace.shared.open(url) }
        case .pauseResumeTimer: toggleTimer(activity.id)
        case .restartTimer: restartTimer(activity.id)
        case .cancelTimer: cancelTimer(activity.id)
        case .openScreenshot: send(.capturePresented)
        case .openShelf: send(.openExpanded(.shelf))
        case .dismiss: activities.remove(id: activity.id, addToHistory: activity.isHistoryEligible)
        }
    }

    func reopenHistoricalActivity(_ activity: ActivityDescriptor) {
        switch activity.kind {
        case .calendar: send(.openExpanded(.agenda))
        case .timer:
            guard let duration = activity.timer?.originalDuration else { return }
            _ = activities.startTimer(duration: duration)
            ensureActivityTicker()
        case .screenshot:
            send(.capturePresented)
        case .shelf:
            send(.openExpanded(.shelf))
        case .media:
            send(.openExpanded(.media))
        case .battery, .audioDevice, .system, .error:
            break
        }
    }

    func addClipboardEntryToShelf(_ entry: ClipboardEntry) {
        do {
            let urls = try clipboard.materializedURLs(for: entry)
            addFiles(urls)
        } catch {
            let activity = ActivityDescriptor.error(title: String(localized: "Ablage fehlgeschlagen"), subtitle: error.localizedDescription)
            activities.upsert(activity)
            send(.activity(activity))
        }
    }

    func copyClipboardEntry(_ entry: ClipboardEntry) {
        clipboard.copy(entry)
        presentClipboardFeedback(for: entry)
    }

    private func presentClipboardFeedback(for entry: ClipboardEntry) {
        let activity = ActivityDescriptor.clipboard(entry)
        activities.upsert(activity)
        send(.activity(activity))
        ensureActivityTicker()
    }

    func copyShelfItem(_ item: ShelfItem) {
        guard item.isAvailable else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item.url as NSURL])
    }

    func copyShelfItemPath(_ item: ShelfItem) {
        guard item.isAvailable else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.url.path, forType: .string)
    }

    func archiveShelfItem(_ item: ShelfItem) {
        guard item.isAvailable else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = item.url.deletingPathExtension().lastPathComponent + ".zip"
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.begin { [weak self] response in
            guard response == .OK, let destination = panel.url, let self else { return }
            Task { @MainActor in
                do {
                    try await Self.createZip(source: item.url, destination: destination)
                    let activity = ActivityDescriptor.shelf(count: 1)
                    var completed = activity
                    completed.title = String(localized: "ZIP erstellt")
                    completed.subtitle = destination.lastPathComponent
                    self.activities.upsert(completed)
                    self.send(.activity(completed))
                } catch {
                    let activity = ActivityDescriptor.error(title: String(localized: "ZIP fehlgeschlagen"), subtitle: error.localizedDescription)
                    self.activities.upsert(activity)
                    self.send(.activity(activity))
                }
                self.ensureActivityTicker()
            }
        }
    }

    func clearLastScreenshot(_ url: URL) {
        if lastScreenshot?.standardizedFileURL == url.standardizedFileURL { lastScreenshot = nil }
    }

    /// macOS shows its own explanation once and lists nooksi in its settings.
    func requestAccessibility() {
        guard !AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else { return }
        openAccessibilitySettings()
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Nooksi-Diagnose.txt"
        panel.allowedContentTypes = [.plainText]
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Task { @MainActor in
                let text = """
                nooksi Diagnose
                Version: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Build: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1")
                macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
                Gerät: \(DeviceIdentity.current)
                Zustand: \(self.stateLogLabel)
                Displayziel: \(self.settings.displayTarget.rawValue)
                Notch-Modus: \(self.settings.displaySettings.notchMode.rawValue)
                Anordnung an echter Notch: \(self.currentDisplayHasPhysicalNotch)
                Shelf-Elemente: \(self.shelf.items.count)
                Medienquelle: \(self.media.source)
                Audioausgabe: \(self.systemAudio.deviceName)
                Software-Lautstärke: \(self.systemAudio.canSetVolume)
                Bildschirmaufnahme erlaubt: \(self.screenshotCaptureService.hasPermission())
                """
                try? text.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }

    private func publish() {
        // Publishing unchanged values would restart SwiftUI animations.
        if isPointerInside != reducer.isHovering { isPointerInside = reducer.isHovering }
        if state != reducer.state { state = reducer.state }
        if isPinned != reducer.isPinned { isPinned = reducer.isPinned }
        updateVisibleMediaRefresh()
    }

    private func updateVisibleMediaRefresh() {
        let isMediaVisible: Bool
        switch state {
        case .expanded(.media): isMediaVisible = true
        default: isMediaVisible = false
        }

        guard isMediaVisible else {
            visibleMediaRefreshTask?.cancel()
            visibleMediaRefreshTask = nil
            return
        }
        guard visibleMediaRefreshTask == nil else { return }

        // Browser tabs do not emit a public notification for every SPA/autoplay
        // transition. Refresh only while the player is actually visible.
        visibleMediaRefreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.mediaHub.refresh()
            }
        }
    }

    private var availablePreferredModule: NotchModule {
        if isModuleEnabled(settings.preferredModule) { return settings.preferredModule }
        return [.media, .shelf, .screenshots, .agenda].first(where: { isModuleEnabled($0) }) ?? .media
    }

    /// Enabled modules in the order chosen in the settings.
    var navigationModules: [NotchModule] {
        settings.modules.filter(\.isEnabled).map { configuration in
            switch configuration.id {
            case .media: .media
            case .files: .shelf
            case .screenshots: .screenshots
            case .agenda: .agenda
            }
        }
    }

    private func isModuleEnabled(_ module: NotchModule) -> Bool {
        let id: FeatureModuleID
        switch module {
        case .media: id = .media
        case .shelf: id = .files
        case .screenshots: id = .screenshots
        case .agenda: id = .agenda
        }
        let configuration = settings.module(id)
        return configuration.isEnabled
    }

    private func finishHoverExit() {
        let old = state
        reducer.reduce(.hoverChanged(false))
        publish()
        if old != state {
            logger.debug("State changed: \(self.stateLogLabel, privacy: .public)")
        }
        scheduleCloseIfNeeded()
    }

    private func handleDragChanged(_ active: Bool) {
        dragExitTask?.cancel()
        dragExitTask = nil
        if active {
            guard !isFileDragActive else { return }
            closeTask?.cancel()
            hoverOpenTask?.cancel()
            isFileDragActive = true
            reducer.reduce(.dragChanged(true))
            publish()
        } else {
            guard isFileDragActive else { return }
            // Releasing the mouse and receiving the drop arrive separately, so
            // give a successful drop the chance to win.
            dragExitTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled, let self else { return }
                self.dragExitTask = nil
                self.isFileDragActive = false
                self.reducer.reduce(.dragChanged(false))
                self.publish()
                self.scheduleCloseIfNeeded()
            }
        }
    }

    private func scheduleDropConfirmation() {
        dropConfirmationTask?.cancel()
        dropConfirmationTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self else { return }
            self.send(.dropConfirmationElapsed)
        }
    }

    private func scheduleCloseIfNeeded() {
        closeTask?.cancel()
        let delay: TimeInterval
        switch state {
        case .glance(let activity):
            // Errors remain visible until the user dismisses or opens the overlay.
            guard activity.kind != .error else { return }
            delay = activity.expiresAt.map { max(0.1, $0.timeIntervalSinceNow) }
                ?? settings.autoCloseDelay
        case .expanded(.screenshots):
            delay = settings.screenshots.previewDuration
        case .expanded:
            delay = settings.autoCloseDelay
        case .idle: return
        }
        closeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.send(.autoClose)
        }
    }

    private func ensureActivityTicker() {
        guard activityTickTask == nil,
              activities.active.contains(where: { $0.isTimerRunning || $0.expiresAt != nil }) else { return }
        activityTickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.activities.tick()
                if !self.activities.active.contains(where: { $0.isTimerRunning || $0.expiresAt != nil }) {
                    self.activityTickTask = nil
                    return
                }
            }
        }
    }

    private var stateLogLabel: String {
        switch state {
        case .idle: "idle"
        case .glance(let activity): "glance.\(activity.kind.rawValue).\(activity.status.rawValue)"
        case .expanded(let module): "expanded.\(module.rawValue)"
        }
    }

    private nonisolated static func createZip(source: URL, destination: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", source.path, destination.path]
            process.terminationHandler = { process in
                if process.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: NSError(
                        domain: "Nooksi.Archive",
                        code: Int(process.terminationStatus),
                        userInfo: [NSLocalizedDescriptionKey: "ditto wurde mit Status \(process.terminationStatus) beendet."]
                    ))
                }
            }
            do { try process.run() }
            catch { continuation.resume(throwing: error) }
        }
    }

}
