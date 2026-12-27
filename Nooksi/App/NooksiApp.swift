import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@main
struct NooksiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView(model: delegate.model)
                .tint(PremiumDesignTokens.interactive)
        }
        .defaultSize(width: 900, height: 660)
        .windowResizability(.contentMinSize)
        .windowStyle(.hiddenTitleBar)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Xcode runs the tests inside the app. The app then stays passive and never
    /// touches the user's settings.
    private static let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    let model = AppModel(defaults: isTesting ? UserDefaults(suiteName: "NooksiTests.host") ?? .standard : .standard)
    private var overlay: OverlayCoordinator?
    private var menuBarController: MenuBarController?
    private let hotKey = GlobalHotKey(id: 1)
    private let areaScreenshotHotKey = GlobalHotKey(id: 2)
    private let windowScreenshotHotKey = GlobalHotKey(id: 3)
    private let displayScreenshotHotKey = GlobalHotKey(id: 4)
    private let clipboardHotKey = GlobalHotKey(id: 5)
    private var clipboardShortcutObserver: AnyCancellable?
    private var shortcutObserver: AnyCancellable?
    private var screenshotShortcutObserver: AnyCancellable?
    private var onboardingWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        guard !Self.isTesting else { return }
        menuBarController = MenuBarController(model: model)
        model.start()
        model.onOnboardingRequested = { [weak self] in self?.showOnboarding() }
        overlay = OverlayCoordinator(model: model)
        overlay?.show()
        menuBarController?.bringToFront()
        hotKey.action = { [weak model] in model?.send(.shortcut) }
        registerMainHotKey(model.settings.globalShortcut)
        registerScreenshotHotKeys(model.settings.screenshots)
        clipboardHotKey.action = { [weak model] in model?.toggleClipboard() }
        // Both values arrive right away, so this also registers it at launch.
        clipboardShortcutObserver = model.settings.$clipboardShortcut.combineLatest(model.settings.$modules)
            .map { shortcut, modules in modules.contains { $0.id == .files && $0.isEnabled } ? shortcut : .off }
            .removeDuplicates()
            .sink { [weak self] shortcut in Task { @MainActor in self?.registerClipboardHotKey(shortcut) } }
        shortcutObserver = model.settings.$globalShortcut.dropFirst().sink { [weak self] shortcut in
            Task { @MainActor in self?.registerMainHotKey(shortcut) }
        }
        screenshotShortcutObserver = model.settings.$screenshots.dropFirst().sink { [weak self] settings in
            Task { @MainActor in self?.registerScreenshotHotKeys(settings) }
        }
        if !model.settings.hasCompletedOnboarding {
            Task { @MainActor [weak self] in self?.showOnboarding() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        menuBarController?.stop()
        overlay?.stop()
        model.stop(); hotKey.unregister(); areaScreenshotHotKey.unregister(); windowScreenshotHotKey.unregister(); displayScreenshotHotKey.unregister(); clipboardHotKey.unregister()
    }

    private func registerScreenshotHotKeys(_ settings: ScreenshotSettings) {
        let modifiers = UInt32(cmdKey | optionKey | controlKey)
        areaScreenshotHotKey.action = { [weak model] in model?.captureScreenshot(.area) }
        windowScreenshotHotKey.action = { [weak model] in model?.captureScreenshot(.window) }
        displayScreenshotHotKey.action = { [weak model] in model?.captureScreenshot(.display) }
        areaScreenshotHotKey.register(keyCode: settings.areaShortcutKeyCode, modifiers: modifiers)
        windowScreenshotHotKey.register(keyCode: settings.windowShortcutKeyCode, modifiers: modifiers)
        displayScreenshotHotKey.register(keyCode: settings.displayShortcutKeyCode, modifiers: modifiers)
    }

    private func registerClipboardHotKey(_ shortcut: ClipboardShortcutChoice) {
        guard let keyCode = shortcut.keyCode else {
            clipboardHotKey.unregister()
            model.updateClipboardHotKeyStatus(noErr)
            return
        }
        model.updateClipboardHotKeyStatus(clipboardHotKey.register(keyCode: keyCode, modifiers: ClipboardShortcutChoice.modifiers))
    }

    private func registerMainHotKey(_ shortcut: GlobalShortcutChoice) {
        let status = hotKey.register(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers)
        model.updateGlobalHotKeyStatus(status)
    }

    private func showOnboarding() {
        if let onboardingWindow {
            NSApp.activate()
            onboardingWindow.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 570),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "nooksi"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: OnboardingView(model: model) { [weak self] in
            self?.onboardingWindow?.close()
        }.font(NooksiTypography.content(size: 14)).tint(PremiumDesignTokens.interactive).preferredColorScheme(.dark))
        window.center()
        onboardingWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

@MainActor
private final class MenuBarController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var ticker: Foundation.Timer?
    private var cancellables: Set<AnyCancellable> = []

    init(model: AppModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
        statusItem.isVisible = true
        refreshButton()

        model.activities.$active
            .combineLatest(model.settings.$mirrorTimersInMenuBar)
            .sink { [weak self] _, _ in
                Task { @MainActor in self?.refreshButton() }
            }
            .store(in: &cancellables)
    }

    func stop() {
        ticker?.invalidate()
        ticker = nil
        cancellables.removeAll()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    func bringToFront() {
        guard let window = statusItem.button?.window else { return }
        // The notch overlay intentionally lives at status-bar level. Keep
        // only nooksi's own status item one step above it so the transparent
        // activation area cannot intercept clicks on the menu-bar button.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.orderFrontRegardless()
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.statusItem.button?.window else { return }
            window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            window.orderFrontRegardless()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func refreshButton() {
        guard let button = statusItem.button else { return }
        button.window?.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        let activeTimer = model.activities.active.first {
            $0.kind == .timer && $0.status != .completed && $0.timer != nil
        }

        if model.settings.mirrorTimersInMenuBar,
           let activity = activeTimer,
           let timer = activity.timer {
            let remaining = MediaTimeFormatter.string(timer.remaining(at: Date()))
            button.image = templateImage(
                named: activity.status == .paused ? "pause.circle.fill" : "timer",
                accessibilityDescription: "Timer \(remaining)"
            )
            button.title = " \(remaining)"
            if activity.status == .active { startTickerIfNeeded() }
            else { stopTicker() }
        } else {
            button.image = templateImage(
                named: "rectangle.topthird.inset.filled",
                accessibilityDescription: "nooksi"
            )
            button.title = ""
            stopTicker()
        }

        button.imagePosition = .imageLeading
        button.toolTip = "nooksi"
    }

    private func templateImage(named name: String, accessibilityDescription: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        image?.isTemplate = true
        return image
    }

    private func startTickerIfNeeded() {
        guard ticker == nil else { return }
        ticker = Foundation.Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshButton() }
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    private func rebuildMenu() {
        menu.removeAllItems()
        addItem(title: String(localized: "nooksi öffnen"), symbol: "arrow.down", action: #selector(openNooksi))

        if model.globalHotKeyStatus == .conflict {
            let warning = NSMenuItem(title: String(localized: "Shortcut-Konflikt – in Einstellungen ändern"), action: nil, keyEquivalent: "")
            warning.image = templateImage(named: "exclamationmark.triangle.fill", accessibilityDescription: "")
            warning.isEnabled = false
            menu.addItem(warning)
        }

        menu.addItem(.separator())
        if let timer = model.activities.active.first(where: { $0.kind == .timer && $0.status != .completed }) {
            let title = NSMenuItem(title: timer.title, action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            addTimerAction(
                title: timer.status == .paused ? String(localized: "Timer fortsetzen") : String(localized: "Timer pausieren"),
                action: #selector(toggleTimer(_:)),
                timerID: timer.id
            )
            addTimerAction(title: String(localized: "Timer neu starten"), action: #selector(restartTimer(_:)), timerID: timer.id)
            addTimerAction(title: String(localized: "Timer abbrechen"), action: #selector(cancelTimer(_:)), timerID: timer.id)
        } else {
            let timerItem = NSMenuItem(title: String(localized: "Timer starten"), action: nil, keyEquivalent: "")
            let timerMenu = NSMenu()
            for minutes in [5, 15, 25] {
                let item = NSMenuItem(title: String(format: String(localized: "%lld Minuten"), minutes), action: #selector(startTimer(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = minutes
                timerMenu.addItem(item)
            }
            timerItem.submenu = timerMenu
            menu.addItem(timerItem)
        }

        menu.addItem(.separator())
        let settingsItem = addItem(title: String(localized: "settings"), symbol: "gear", action: #selector(openSettings))
        settingsItem.keyEquivalent = ","
        settingsItem.keyEquivalentModifierMask = [.command]
        if model.updateController.configurationState == .ready {
            let title = model.updateController.pendingVersion.map { String(format: String(localized: "Update auf %@ installieren …"), $0) }
            addItem(title: title ?? String(localized: "Nach Updates suchen …"), symbol: "arrow.down.circle", action: #selector(checkForUpdates))
        }
        menu.addItem(.separator())
        let quitItem = addItem(title: String(localized: "quit"), action: #selector(quit))
        quitItem.keyEquivalent = "q"
        quitItem.keyEquivalentModifierMask = [.command]
    }

    @discardableResult
    private func addItem(title: String, symbol: String? = nil, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol { item.image = templateImage(named: symbol, accessibilityDescription: "") }
        menu.addItem(item)
        return item
    }

    private func addTimerAction(title: String, action: Selector, timerID: String) {
        let item = addItem(title: title, action: action)
        item.representedObject = timerID
    }

    @objc private func openNooksi() {
        model.send(.shortcut)
    }

    @objc private func openSettings() {
        model.openSettingsAction?()
    }

    @objc private func checkForUpdates() {
        model.updateController.checkForUpdates()
    }

    @objc private func startTimer(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        model.startTimer(minutes: Double(minutes))
    }

    @objc private func toggleTimer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.toggleTimer(id)
    }

    @objc private func restartTimer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.restartTimer(id)
    }

    @objc private func cancelTimer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.cancelTimer(id)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
