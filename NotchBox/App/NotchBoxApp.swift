import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

@main
struct NotchBoxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Notch Box", systemImage: "rectangle.topthird.inset.filled") {
            SettingsLink { Label(String(localized: "settings"), systemImage: "gear") }
            Divider()
            Button(String(localized: "quit")) { NSApplication.shared.terminate(nil) }
        }
        Settings {
            SettingsView(model: delegate.model)
        }
        .defaultSize(width: 900, height: 660)
        .windowResizability(.contentMinSize)
        .windowToolbarStyle(.unified)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var overlay: OverlayCoordinator?
    private let hotKey = GlobalHotKey(id: 1)
    private let areaScreenshotHotKey = GlobalHotKey(id: 2)
    private let windowScreenshotHotKey = GlobalHotKey(id: 3)
    private let displayScreenshotHotKey = GlobalHotKey(id: 4)
    private var shortcutObserver: AnyCancellable?
    private var screenshotShortcutObserver: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.start()
        overlay = OverlayCoordinator(model: model)
        overlay?.show()
        hotKey.action = { [weak model] in model?.send(.shortcut) }
        hotKey.register(keyCode: model.settings.shortcutKeyCode)
        registerScreenshotHotKeys(model.settings.screenshots)
        shortcutObserver = model.settings.$shortcutKeyCode.dropFirst().sink { [weak hotKey] keyCode in
            Task { @MainActor in hotKey?.register(keyCode: keyCode) }
        }
        screenshotShortcutObserver = model.settings.$screenshots.dropFirst().sink { [weak self] settings in
            Task { @MainActor in self?.registerScreenshotHotKeys(settings) }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop(); hotKey.unregister(); areaScreenshotHotKey.unregister(); windowScreenshotHotKey.unregister(); displayScreenshotHotKey.unregister()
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
}
