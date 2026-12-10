import Foundation
import Sparkle

@MainActor
@Observable
final class UpdaterService {
    private let updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    var automaticChecksEnabled: Bool {
        get { self.updaterController.updater.automaticallyChecksForUpdates }
        set { self.updaterController.updater.automaticallyChecksForUpdates = newValue }
    }

    var canCheckForUpdates: Bool {
        self.updaterController.updater.canCheckForUpdates
    }

    var lastUpdateCheckDate: Date? {
        self.updaterController.updater.lastUpdateCheckDate
    }

    func checkForUpdates() {
        self.updaterController.checkForUpdates(nil)
    }
}
