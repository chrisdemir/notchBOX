import AppKit
import Foundation
import Testing
@testable import Nooksi

@MainActor
struct ActivityCenterTests {
    @Test func clipboardFeedbackIsShortLivedAndDescribesLinks() {
        let now = Date(timeIntervalSince1970: 1_000)
        let entry = ClipboardEntry(
            id: UUID(),
            kind: .text,
            text: "https://example.com/path",
            fileURLs: [],
            imageURL: nil,
            fingerprint: "link",
            createdAt: now,
            isPinned: false
        )

        let activity = ActivityDescriptor.clipboard(entry, now: now)

        #expect(activity.kind == .system)
        #expect(activity.priority == .userAction)
        #expect(activity.title == "Link kopiert")
        #expect(activity.subtitle == "example.com")
        #expect(activity.expiresAt == now.addingTimeInterval(2.4))
        #expect(!activity.isHistoryEligible)
    }

    @Test func manualSelectionSurvivesNormalEventsButCriticalErrorsPreempt() throws {
        let defaults = try testDefaults("ActivityPriority")
        let center = ActivityCenter(defaults: defaults, deviceID: "test")
        let media = ActivityDescriptor.media(title: "Video", subtitle: "YouTube", isPlaying: false, progress: 0.2)
        center.upsert(media)
        let shelf = ActivityDescriptor.shelf(count: 1)
        center.upsert(shelf)
        #expect(center.selectedActivity?.id == shelf.id)

        center.select(id: media.id)
        let secondShelf = ActivityDescriptor.shelf(count: 2)
        center.upsert(secondShelf)
        #expect(center.selectedActivity?.id == media.id)

        let error = ActivityDescriptor.error(title: "Fehler", subtitle: "Test")
        center.upsert(error)
        #expect(center.selectedActivity?.id == error.id)
        #expect(!center.isManualSelection)
    }

    @Test func pausedTimerDoesNotAdvanceAndResumeUsesRemainingTime() throws {
        let defaults = try testDefaults("TimerPause")
        let center = ActivityCenter(defaults: defaults, deviceID: "test")
        let start = Date(timeIntervalSince1970: 10_000)
        let id = try #require(center.startTimer(duration: 60, now: start))

        center.toggleTimer(id: id, now: start.addingTimeInterval(10))
        let paused = try #require(center.active.first(where: { $0.id == id }))
        #expect(paused.status == .paused)
        #expect(paused.timer?.remaining(at: start.addingTimeInterval(100)) == 50)

        center.toggleTimer(id: id, now: start.addingTimeInterval(100))
        center.tick(now: start.addingTimeInterval(149))
        #expect(center.active.first(where: { $0.id == id })?.status == .active)
        center.tick(now: start.addingTimeInterval(151))
        #expect(center.active.first(where: { $0.id == id })?.status == .completed)
        #expect(center.history.first?.title == "Timer beendet")
    }

    @Test func aFinishedTimerIsReportedOnceAndTheNextOneTakesOver() throws {
        let center = ActivityCenter(defaults: try testDefaults("TimerSound"), deviceID: "test")
        let start = Date(timeIntervalSince1970: 10_000)
        var finished: [String] = []
        center.onTimerFinished = { finished.append($0.id) }
        let long = try #require(center.startTimer(duration: 300, now: start))
        let short = try #require(center.startTimer(duration: 60, now: start))
        #expect(ActivityCenter.currentTimer(in: center.active)?.id == short)
        for second in [59.0, 60, 61, 70] { center.tick(now: start.addingTimeInterval(second)) }
        #expect(finished == [short])
        #expect(ActivityCenter.currentTimer(in: center.active)?.id == long)
        center.toggleTimer(id: long, now: start.addingTimeInterval(80))
        #expect(ActivityCenter.currentTimer(in: center.active)?.status == .paused)
    }

    @Test func theTimerSoundCanBeSwitchedOff() throws {
        let model = AppModel(defaults: .temporary())
        var sounds = 0
        model.playTimerSound = { sounds += 1 }
        _ = model.activities.startTimer(duration: 1, now: Date(timeIntervalSinceNow: -5))
        model.activities.tick()
        #expect(sounds == 1)
        model.settings.playsTimerSound = false
        _ = model.activities.startTimer(duration: 1, now: Date(timeIntervalSinceNow: -5))
        model.activities.tick()
        #expect(sounds == 1)
    }

    @Test func theClipboardShortcutOpensAndClosesTheHistory() {
        let model = AppModel(defaults: .temporary())
        model.send(.openExpanded(.shelf))
        #expect(!model.showsClipboard)
        model.toggleClipboard()
        #expect(model.state == .expanded(.shelf) && model.showsClipboard)
        model.toggleClipboard()
        #expect(model.state == .idle)
        model.settings.updateModule(.files) { $0.isEnabled = false }
        model.toggleClipboard()
        #expect(model.state == .idle)
    }

    @Test func aCaptureKeepsTheStartPage() {
        let model = AppModel(defaults: .temporary())
        model.settings.preferredModule = .agenda
        model.presentCapture(URL(fileURLWithPath: "/etc/hosts"))
        #expect(model.state == .expanded(.screenshots))
        #expect(model.settings.preferredModule == .agenda)
        #expect(model.shelf.items.count == 1)
    }

    @Test func settingsFromBeforeThisVersionGetTheNewDefaults() throws {
        let defaults = UserDefaults.temporary()
        let key = "settings.\(DeviceIdentity.current)"
        AppSettingsStore(defaults: defaults).hoverDelay = 0.6
        let stored = try #require(defaults.data(forKey: key))
        var json = try #require(JSONSerialization.jsonObject(with: stored) as? [String: Any])
        json["playsTimerSound"] = nil; json["clipboardShortcut"] = nil
        defaults.set(try JSONSerialization.data(withJSONObject: json), forKey: key)
        let old = AppSettingsStore(defaults: defaults)
        #expect(old.hoverDelay == 0.6 && old.playsTimerSound && old.clipboardShortcut == .controlOptionV)
        old.playsTimerSound = false; old.clipboardShortcut = .off
        let saved = AppSettingsStore(defaults: defaults)
        #expect(!saved.playsTimerSound && saved.clipboardShortcut == .off)
        #expect(saved.screenshots.shortcutTitle(for: .area) == "⌃⌥⌘1")
    }

    @Test func activityHistoryKeepsOnlyTenRecentEligibleEvents() throws {
        let defaults = try testDefaults("ActivityHistory")
        let center = ActivityCenter(defaults: defaults, deviceID: "test")
        let base = Date(timeIntervalSince1970: 20_000)
        for index in 0..<12 {
            let event = ActivityDescriptor.screenshot(title: "Screenshot \(index)", now: base.addingTimeInterval(Double(index * 10)))
            center.upsert(event)
            center.tick(now: base.addingTimeInterval(Double(index * 10 + 6)))
        }
        #expect(center.history.count == 10)
        #expect(center.history.first?.title == "Screenshot 11")
        #expect(center.history.last?.title == "Screenshot 2")
    }

    @Test func pausedTimerPersistsAcrossActivityCenterRecreation() throws {
        let defaults = try testDefaults("TimerPersistence")
        let now = Date()
        let first = ActivityCenter(defaults: defaults, deviceID: "test")
        let id = try #require(first.startTimer(duration: 300, now: now))
        first.toggleTimer(id: id, now: now.addingTimeInterval(40))

        let restored = ActivityCenter(defaults: defaults, deviceID: "test")
        let timer = try #require(restored.active.first(where: { $0.id == id }))
        #expect(timer.status == .paused)
        #expect(timer.timer?.remainingDuration == 260)
    }

    private func testDefaults(_ name: String) throws -> UserDefaults {
        let suite = "PremiumFeatureTests.\(name).\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }
}

@MainActor
struct ClipboardStoreTests {
    @Test func sensitivePasteboardTypesAreRejected() {
        #expect(ClipboardStore.shouldIgnore(typeIdentifiers: ["org.nspasteboard.ConcealedType"]))
        #expect(ClipboardStore.shouldIgnore(typeIdentifiers: ["com.agilebits.onepassword"] ))
        #expect(ClipboardStore.shouldIgnore(typeIdentifiers: ["org.keepassxc.password"] ))
        #expect(ClipboardStore.shouldIgnore(typeIdentifiers: ["public.utf8-plain-text", "org.nspasteboard.TransientType"]))
        #expect(ClipboardStore.shouldIgnore(typeIdentifiers: ["public.utf8-plain-text", "org.nspasteboard.AutoGeneratedType"]))
        #expect(!ClipboardStore.shouldIgnore(typeIdentifiers: ["public.utf8-plain-text"]))
    }

    /// Copies invented text on a pasteboard of its own while `app` is in front.
    private final class Source { var app = "com.apple.TextEdit" }

    @Test func unmarkedTextFromPasswordManagersIsNeverStored() throws {
        let source = Source()
        let (store, _, pasteboard) = try makeMonitoredStore("PasswordSource", source: source)
        defer { store.stop(); pasteboard.releaseGlobally() }
        var captured = 0
        store.onEntryCaptured = { _ in captured += 1 }

        func copy(_ text: String) { pasteboard.clearContents(); pasteboard.setString(text, forType: .string) }
        for app in ["com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.1password.1password", "com.bitwarden.desktop"] {
            source.app = app
            store.pollPasteboard()
            copy("erfunden \(app)")
            store.pollPasteboard()
            #expect(store.entries.isEmpty, "\(app)")
        }

        // Copying and leaving the app before the next look.
        source.app = "com.apple.Passwords"; store.pollPasteboard()
        copy("erfunden, dann gewechselt")
        source.app = "com.apple.Safari"; store.noteActivation(of: source.app)
        store.pollPasteboard()
        #expect(store.entries.isEmpty)

        // Opening the app, copying and leaving, all between two looks.
        store.noteActivation(of: "com.apple.Passwords")
        copy("erfunden, kurz geöffnet")
        store.noteActivation(of: source.app)
        store.pollPasteboard()
        #expect(store.entries.isEmpty && captured == 0)

        copy("Einkaufsliste")
        store.pollPasteboard()
        #expect(store.entries.map(\.text) == ["Einkaufsliste"] && captured == 1)
    }

    @Test func markedTextIsNeverStored() throws {
        let source = Source()
        let (store, _, pasteboard) = try makeMonitoredStore("Marked", source: source)
        defer { store.stop(); pasteboard.releaseGlobally() }
        for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType"] {
            pasteboard.clearContents()
            pasteboard.setString("erfunden", forType: .string)
            pasteboard.setString("", forType: .init(marker))
            store.pollPasteboard()
            #expect(store.entries.isEmpty, "\(marker)")
        }
    }

    @Test func suggestedPasswordsAreRecognisedFromAnyApp() throws {
        let source = Source()
        let (store, _, pasteboard) = try makeMonitoredStore("Suggested", source: source)
        defer { store.stop(); pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("erfund-enesPa-sswor7", forType: .string)
        store.pollPasteboard()
        #expect(store.entries.isEmpty)
        for text in ["berlin-muench-hambur", "Treffpunkt 18:30", "2026-12-23", "123456-123456-123456"] {
            #expect(!ClipboardStore.looksLikeSuggestedPassword(text), "\(text)")
        }
        #expect(!ClipboardStore.isPasswordManager("com.apple.passwordsimilar"))
    }

    private func makeMonitoredStore(_ name: String, source: Source) throws -> (ClipboardStore, URL, NSPasteboard) {
        let defaults = try #require(UserDefaults(suiteName: "PremiumFeatureTests.\(name).\(UUID())"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NooksiTests-\(UUID().uuidString)", isDirectory: true)
        let pasteboard = NSPasteboard.withUniqueName()
        let store = ClipboardStore(
            defaults: defaults, deviceID: "test", storageDirectory: directory, pasteboard: pasteboard,
            activeApplication: { source.app }
        )
        return (store, directory, pasteboard)
    }

    @Test func duplicateClipboardTextMovesToFrontWithoutCreatingCopies() throws {
        let (store, _) = try makeStore("ClipboardDedupe")
        let first = try #require(store.addText("Premium text", now: Date(timeIntervalSince1970: 1)))
        let second = try #require(store.addText("Premium text", now: Date(timeIntervalSince1970: 2)))
        #expect(store.entries.count == 1)
        #expect(first.id == second.id)
        #expect(store.entries[0].createdAt == Date(timeIntervalSince1970: 2))
    }

    @Test func clipboardHistoryIsLimitedToTwentyFiveEntries() throws {
        let (store, _) = try makeStore("ClipboardLimit")
        for index in 0..<30 { store.addText("Entry \(index)") }
        #expect(store.entries.count == ClipboardStore.maximumEntryCount)
        #expect(store.entries.first?.text == "Entry 29")
        #expect(store.entries.last?.text == "Entry 5")
    }

    @Test func textCanBeMaterializedForShelfWithoutChangingClipboardEntry() throws {
        let (store, directory) = try makeStore("ClipboardMaterialize")
        let entry = try #require(store.addText("Local only"))
        let urls = try store.materializedURLs(for: entry)
        #expect(urls.count == 1)
        #expect(try String(contentsOf: urls[0], encoding: .utf8) == "Local only")
        #expect(store.entries.first == entry)
        #expect(urls[0].path.hasPrefix(directory.path))
    }

    private func makeStore(_ name: String) throws -> (ClipboardStore, URL) {
        let suite = "PremiumFeatureTests.\(name).\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("NooksiTests-\(UUID().uuidString)", isDirectory: true)
        let pasteboard = NSPasteboard(name: .init("\(suite).pasteboard"))
        return (ClipboardStore(defaults: defaults, deviceID: "test", storageDirectory: directory, pasteboard: pasteboard), directory)
    }
}
