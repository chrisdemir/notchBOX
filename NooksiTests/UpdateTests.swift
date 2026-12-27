import Foundation
import Testing
@testable import Nooksi

struct UpdateTests {
    private static let key = Data(repeating: 7, count: 32).base64EncodedString()

    @Test func onlyReleaseBuildsWithSecureFeedAndKeyUpdateThemselves() {
        #expect(UpdateController.isConfigured(feed: "https://example.com/appcast.xml", publicKey: Self.key))
        #expect(!UpdateController.isConfigured(feed: "http://example.com/appcast.xml", publicKey: Self.key))
        #expect(!UpdateController.isConfigured(feed: "https://example.com/appcast.xml", publicKey: ""))
        #expect(!UpdateController.isConfigured(feed: "https://example.com/appcast.xml", publicKey: "$(SPARKLE_PUBLIC_ED_KEY)"))
        #expect(!UpdateController.isConfigured(feed: nil, publicKey: nil))
    }

    @Test func noticeNamesTheVersionAndLeaves() {
        let now = Date()
        let activity = ActivityDescriptor.update(version: "1.2.0", now: now)
        #expect(activity.title.contains("1.2.0"))
        #expect(activity.expiresAt.map { $0 > now } == true)
        #expect(!activity.isHistoryEligible)
    }
}
