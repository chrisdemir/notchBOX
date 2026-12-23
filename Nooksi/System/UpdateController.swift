import Combine
import Foundation
import Sparkle

@MainActor
final class UpdateController: ObservableObject {
    enum ConfigurationState: Equatable {
        case ready
        case developmentBuild
    }

    @Published private(set) var configurationState: ConfigurationState = .developmentBuild
    private let controller: SPUStandardUpdaterController

    init(bundle: Bundle = .main) {
        controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String ?? ""
        let publicKey = bundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        guard feed.hasPrefix("https://"), !publicKey.isEmpty else { return }
        controller.startUpdater()
        configurationState = .ready
    }

    func checkForUpdates() {
        guard configurationState == .ready else { return }
        controller.checkForUpdates(nil)
    }
}
