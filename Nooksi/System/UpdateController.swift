import Combine
import Foundation
import Sparkle

/// Looks for new releases with Sparkle. Only release builds carry a feed and
/// a public key; builds made with install.sh never replace themselves.
@MainActor
final class UpdateController: NSObject, ObservableObject {
    enum ConfigurationState: Equatable {
        case ready
        case developmentBuild
    }

    @Published private(set) var configurationState: ConfigurationState = .developmentBuild
    /// Version found in the background that the user has not looked at yet.
    @Published private(set) var pendingVersion: String?
    @Published private(set) var lastCheck: Date?
    /// Called once per version found in the background.
    var onUpdateFound: ((String) -> Void)?

    private var controller: SPUStandardUpdaterController?
    private var lastCheckObserver: AnyCancellable?

    init(bundle: Bundle = .main) {
        super.init()
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String
        let publicKey = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        guard Self.isConfigured(feed: feed, publicKey: publicKey) else { return }
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self)
        configurationState = .ready
    }

    nonisolated static func isConfigured(feed: String?, publicKey: String?) -> Bool {
        guard let feed, let publicKey else { return false }
        return feed.hasPrefix("https://") && Data(base64Encoded: publicKey)?.count == 32
    }

    func start() {
        guard let controller else { return }
        controller.startUpdater()
        lastCheckObserver = controller.updater.publisher(for: \.lastUpdateCheckDate).sink { [weak self] date in
            MainActor.assumeIsolated { self?.lastCheck = date }
        }
    }

    /// Also brings an update that was already found to the front.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    var checksAutomatically: Bool {
        get { controller?.updater.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); controller?.updater.automaticallyChecksForUpdates = newValue }
    }

    var installsAutomatically: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set { objectWillChange.send(); controller?.updater.automaticallyDownloadsUpdates = newValue }
    }

    private func found(_ version: String) {
        guard pendingVersion != version else { return }
        pendingVersion = version
        onUpdateFound?(version)
    }
}

/// Sparkle calls these on the main thread.
extension UpdateController: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// A window behind other apps would go unnoticed, as nooksi has no Dock icon.
    /// The island and the menu announce the update instead.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { found(version) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated { pendingVersion = nil }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { pendingVersion = nil }
    }
}
