import AppKit
import Combine
import Foundation
import OSLog
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var state: NotchState = .idle
    @Published private(set) var media: MediaSnapshot = .empty
    @Published var currentDisplayHasPhysicalNotch = false
    @Published var currentNotchWidth: CGFloat = 180
    @Published private(set) var systemVolume: Double = 0
    @Published private(set) var systemAudio: SystemAudioSnapshot = .unavailable
    @Published private(set) var lastScreenshot: URL?
    @Published private(set) var screenshotError: String?
    @Published private(set) var isOverlayHiddenForCapture = false
    @Published private(set) var isFileDragActive = false
    @Published private(set) var isPinned = false

    let settings = AppSettingsStore()
    let shelf = ShelfStore()
    let mediaHub = MediaProviderHub()
    let systemMonitor = SystemActivityMonitor()
    let screenshotMonitor = ScreenshotMonitor()
    let screenshotCaptureService = ScreenshotCaptureService()

    private var reducer = NotchStateReducer()
    private var hoverOpenTask: Task<Void, Never>?
    private var hoverExitTask: Task<Void, Never>?
    private var closeTask: Task<Void, Never>?
    private var dragExpansionTask: Task<Void, Never>?
    private var dragExitTask: Task<Void, Never>?
    private var isFileDragInsideActivationZone = false
    private var dropConfirmationTask: Task<Void, Never>?
    private var expiryTask: Task<Void, Never>?
    private var visibleMediaRefreshTask: Task<Void, Never>?
    private var suppressMediaGlancesUntil = Date.distantPast
    private var cancellables: Set<AnyCancellable> = []
    private let logger = Logger(subsystem: "com.chrisdemir.NotchBox", category: "State")

    func start() {
        reducer = NotchStateReducer(
            selectedModule: availablePreferredModule,
            useCompactOnHover: settings.useCompactOnHover
        )
        settings.$useCompactOnHover.dropFirst().sink { [weak self] enabled in
            Task { @MainActor in self?.reducer.setUseCompactOnHover(enabled) }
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
        settings.$modules.dropFirst().sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let mediaAvailable = self.settings.module(.media).isEnabled &&
                    !self.media.title.isEmpty && self.media.capabilities.contains(.playPause)
                self.send(.mediaAvailabilityChanged(mediaAvailable))
                if case .expanded(let module) = self.state, !self.isModuleEnabled(module) {
                    self.send(.selectModule(self.availablePreferredModule))
                }
            }
        }.store(in: &cancellables)
        shelf.load(policy: settings.shelfRetention)
        screenshotMonitor.onScreenshot = { [weak self] url in
            guard let self else { return }
            let count = self.shelf.add(
                urls: [url],
                policy: self.settings.shelfRetention,
                expiresAt: Date().addingTimeInterval(300)
            )
            if count > 0 { self.send(.filesDropped(count)) }
        }
        if settings.autoCollectScreenshots { screenshotMonitor.start() }
        mediaHub.onSnapshot = { [weak self] snapshot in
            guard let self else { return }
            let changed = !snapshot.title.isEmpty && snapshot.title != self.media.title
            self.media = snapshot
            self.send(.mediaAvailabilityChanged(
                self.settings.module(.media).isEnabled &&
                    !snapshot.title.isEmpty && snapshot.capabilities.contains(.playPause)
            ))
            if changed, Date() >= self.suppressMediaGlancesUntil {
                self.send(.activity(.init(kind: .media(title: snapshot.title), createdAt: Date())))
            }
        }
        systemMonitor.onActivity = { [weak self] activity in
            guard let self else { return }
            if case .system(let kind, let value) = activity.kind, kind == .volume || kind == .mute { self.systemVolume = value }
            if self.settings.audio.showHUD && self.settings.module(.systemHUD).isEnabled {
                self.send(.activity(activity))
            }
        }
        systemMonitor.onAudioSnapshot = { [weak self] snapshot in
            guard let self else { return }
            self.systemAudio = snapshot
            self.systemVolume = snapshot.volume
        }
        mediaHub.start(); systemMonitor.start()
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

    func stop() {
        hoverOpenTask?.cancel()
        hoverExitTask?.cancel()
        closeTask?.cancel()
        dragExpansionTask?.cancel()
        dragExitTask?.cancel()
        dropConfirmationTask?.cancel()
        expiryTask?.cancel()
        visibleMediaRefreshTask?.cancel()
        visibleMediaRefreshTask = nil
        cancellables.removeAll()
        mediaHub.stop()
        systemMonitor.stop()
        screenshotMonitor.stop()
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
            hoverOpenTask = Task { [weak self] in
                guard let self else { return }
                try? await Task.sleep(for: .seconds(self.settings.hoverDelay))
                guard !Task.isCancelled else { return }
                self.send(.hoverDelayElapsed)
            }
            return
        }
        if case .hoverChanged(false) = event {
            hoverOpenTask?.cancel()
            hoverExitTask?.cancel()
            hoverExitTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, let self else { return }
                self.finishHoverExit()
            }
            return
        }
        if case .clicked = event {
            if case .expanded = state { prepareForExplicitClose() }
            else { mediaHub.refresh() }
        }
        if case .shortcut = event {
            if case .expanded = state { prepareForExplicitClose() }
            else { mediaHub.refresh() }
        }
        if case .dismiss = event { prepareForExplicitClose() }
        if case .selectModule(.media) = event { mediaHub.refresh() }
        if case .openExpanded(.media) = event { mediaHub.refresh() }
        if case .selectModule(let module) = event { settings.preferredModule = module }
        if case .openExpanded(let module) = event { settings.preferredModule = module }
        if case .filesDropped = event {
            dragExpansionTask?.cancel()
            dragExpansionTask = nil
            dragExitTask?.cancel()
            dragExitTask = nil
            isFileDragInsideActivationZone = false
            isFileDragActive = false
        }
        if case .interactionChanged(true) = event { closeTask?.cancel() }
        let old = state
        reducer.reduce(event); publish()
        if old != state { logger.debug("State changed: \(String(describing: self.state), privacy: .public)") }
        scheduleCloseIfNeeded()
        if case .filesDropped = event { scheduleDropConfirmation() }
    }

    func addFiles(_ urls: [URL]) {
        let count = shelf.add(urls: urls, policy: settings.shelfRetention)
        if count > 0 { send(.filesDropped(count)) }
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
        switch command {
        case .playPause:
            media.isPlaying.toggle()
            media.observedAt = Date()
        case .seek(let seconds):
            media.elapsed = min(max(seconds, 0), max(media.duration, 0))
            media.observedAt = Date()
        case .previous, .next, .setVolume:
            break
        }
        mediaHub.send(command)
    }
    func setMediaVolume(_ value: Double) {
        if media.capabilities.contains(.volume) {
            media.volume = value
            mediaHub.send(.setVolume(value))
        } else {
            setSystemVolume(value)
        }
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

    func captureScreenshot(_ mode: ScreenshotCaptureMode) {
        guard settings.module(.screenshots).isEnabled else { return }
        screenshotError = nil
        isOverlayHiddenForCapture = true
        Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(180))
            do {
                let url = try await self.screenshotCaptureService.capture(mode: mode, settings: self.settings.screenshots)
                self.isOverlayHiddenForCapture = false
                guard let url else { return }
                self.lastScreenshot = url
                try? await Task.sleep(for: .milliseconds(80))
                if self.settings.screenshots.addToShelf {
                    let expiry = Date().addingTimeInterval(self.settings.screenshots.cleanupInterval)
                    _ = self.shelf.add(urls: [url], policy: self.settings.shelfRetention, expiresAt: expiry)
                }
                self.send(.openExpanded(.screenshots))
            } catch {
                self.isOverlayHiddenForCapture = false
                self.screenshotError = error.localizedDescription
            }
        }
    }

    func clearLastScreenshot(_ url: URL) {
        if lastScreenshot?.standardizedFileURL == url.standardizedFileURL { lastScreenshot = nil }
    }

    func openScreenRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") else { return }
        NSWorkspace.shared.open(url)
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "NotchBox-Diagnose.txt"
        panel.allowedContentTypes = [.plainText]
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            Task { @MainActor in
                let text = """
                Notch Box Diagnose
                Version: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Build: \(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1")
                macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
                Gerät: \(DeviceIdentity.current)
                Zustand: \(String(describing: self.state))
                Displayziel: \(self.settings.displayTarget.rawValue)
                Physische Notch: \(self.currentDisplayHasPhysicalNotch)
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
        state = reducer.state
        isPinned = reducer.isPinned
        updateVisibleMediaRefresh()
    }

    private func updateVisibleMediaRefresh() {
        let isMediaVisible: Bool
        switch state {
        case .compact(.media), .expanded(.media): isMediaVisible = true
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
        return [.media, .shelf, .screenshots, .clock].first(where: { isModuleEnabled($0) }) ?? .media
    }

    private func isModuleEnabled(_ module: NotchModule) -> Bool {
        let id: FeatureModuleID
        switch module {
        case .media: id = .media
        case .shelf: id = .files
        case .screenshots: id = .screenshots
        case .clock: id = .clock
        }
        let configuration = settings.module(id)
        return configuration.isEnabled
    }

    private func prepareForExplicitClose() {
        mediaHub.cancelPendingRefresh()
        suppressMediaGlancesUntil = Date().addingTimeInterval(0.8)
    }

    private func finishHoverExit() {
        let old = state
        reducer.reduce(.hoverChanged(false))
        publish()
        if old != state {
            logger.debug("State changed: \(String(describing: self.state), privacy: .public)")
        }
        scheduleCloseIfNeeded()
    }

    private func handleDragChanged(_ active: Bool) {
        if active {
            isFileDragInsideActivationZone = true
            dragExitTask?.cancel()
            dragExitTask = nil
            guard !isFileDragActive else {
                scheduleDragExpansionIfNeeded()
                return
            }
            dragExpansionTask?.cancel()
            dragExpansionTask = nil
            closeTask?.cancel()
            hoverOpenTask?.cancel()
            isFileDragActive = true
            let old = state
            reducer.reduce(.dragChanged(true))
            publish()
            if old != state { logger.debug("State changed: \(String(describing: self.state), privacy: .public)") }
            scheduleDragExpansionIfNeeded()
        } else {
            isFileDragInsideActivationZone = false
            guard isFileDragActive else { return }
            dragExitTask?.cancel()
            dragExitTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled, let self, self.isFileDragActive else { return }
                self.dragExitTask = nil
                self.dragExpansionTask?.cancel()
                self.dragExpansionTask = nil
                self.isFileDragActive = false
                let old = self.state
                self.reducer.reduce(.dragChanged(false))
                self.publish()
                if old != self.state { self.logger.debug("State changed: \(String(describing: self.state), privacy: .public)") }
                self.scheduleCloseIfNeeded()
            }
        }
    }

    private func scheduleDragExpansionIfNeeded() {
        guard dragExpansionTask == nil,
              isFileDragActive,
              case .compact(.shelf) = state
        else { return }
        dragExpansionTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.dragExpansionTask = nil
            guard self.isFileDragActive, self.isFileDragInsideActivationZone else { return }
            self.send(.dragExpansionElapsed)
        }
    }

    private func scheduleDropConfirmation() {
        dropConfirmationTask?.cancel()
        dropConfirmationTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, let self else { return }
            self.send(.dropConfirmationElapsed)
        }
    }

    private func scheduleCloseIfNeeded() {
        closeTask?.cancel()
        switch state {
        case .glance, .compact, .expanded: break
        case .idle: return
        }
        closeTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .seconds(self.settings.autoCloseDelay))
            guard !Task.isCancelled else { return }
            self.send(.autoClose)
        }
    }
}
