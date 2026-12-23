import AppKit
import Foundation
import Testing
@testable import Nooksi

@MainActor
struct ShelfStoreTests {
    @Test func exportedFileUsesNativeFileURLAndInternalMarker() throws {
        let url = URL(fileURLWithPath: "/tmp/Ein Ordner/Datei ü.pdf")
        let item = ShelfFileDragView.pasteboardItem(for: url)
        #expect(item.types.contains(.fileURL))
        #expect(item.types.contains(NooksiPasteboardTypes.shelfItem))
        let encoded = try #require(item.string(forType: .fileURL))
        #expect(URL(string: encoded) == url)
    }

    @Test func addingReferencesNeverMutatesSource() throws {
        let suite = "ShelfStoreTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = ShelfStore(defaults: defaults, deviceID: "test")
        let url = URL(fileURLWithPath: "/tmp/nooksi-source.txt")
        #expect(store.add(urls: [url, url], policy: .manual) == 1)
        #expect(store.items.count == 1)
        #expect(store.items[0].url == url)
        store.clear(policy: .manual)
        #expect(store.items.isEmpty)
    }

    @Test func retentionIntervalsAreExact() {
        #expect(ShelfRetentionPolicy.session.interval == nil)
        #expect(ShelfRetentionPolicy.fifteenMinutes.interval == 900)
        #expect(ShelfRetentionPolicy.oneHour.interval == 3600)
        #expect(ShelfRetentionPolicy.oneDay.interval == 86400)
    }

    @Test func expiredPersistentItemsAreRemovedOnLoad() throws {
        let suite = "ShelfExpiryTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let old = ShelfItem(url: URL(fileURLWithPath: "/tmp/old.txt"), now: Date(timeIntervalSince1970: 0))
        defaults.set(try JSONEncoder().encode([old]), forKey: "shelf.test")
        let store = ShelfStore(defaults: defaults, deviceID: "test")
        store.load(policy: .fifteenMinutes, now: Date(timeIntervalSince1970: 901))
        #expect(store.items.isEmpty)
    }

    @Test func automaticScreenshotReferenceExpiresIndependently() throws {
        let suite = "ShelfScreenshotExpiryTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        let store = ShelfStore(defaults: defaults, deviceID: "test")
        let now = Date(timeIntervalSince1970: 1_000)
        let url = URL(fileURLWithPath: "/tmp/Screenshot.png")
        #expect(store.add(urls: [url], policy: .manual, expiresAt: now.addingTimeInterval(300)) == 1)
        store.expire(policy: .manual, now: now.addingTimeInterval(301))
        #expect(store.items.isEmpty)
    }
}
