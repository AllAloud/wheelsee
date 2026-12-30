import AppKit
import SwiftUI
import WheelSeeCore
#if WHEELSEE_UPDATER
import Sparkle
#endif

@MainActor
final class WheelSeeUpdater: NSObject, ObservableObject {
    @Published private(set) var available = false
    @Published private(set) var automaticChecks = false
    @Published private(set) var automaticInstall = false
    #if WHEELSEE_UPDATER
    private var standard: SPUStandardUpdaterController?
    private var policy: UpdatePolicy?
    #endif

    func start() {
        #if WHEELSEE_UPDATER
        guard standard == nil else { return }
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "x86_64"
        #endif
        let info = Bundle.main.infoDictionary ?? [:]
        guard let feed = info["SUFeedURL"] as? String,
              let key = info["SUPublicEDKey"] as? String,
              let build = info["CFBundleVersion"] as? String,
              info["SURequireSignedFeed"] as? Bool == true,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SURequireFeedBundleIdentifier"] as? Bool == true,
              let verified = UpdatePolicy(feed: feed, publicKey: key, build: build, architecture: architecture)
        else { return }
        policy = verified
        let updater = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        updater.startUpdater()
        standard = updater
        automaticChecks = updater.updater.automaticallyChecksForUpdates
        automaticInstall = automaticChecks && updater.updater.automaticallyDownloadsUpdates
        available = true
        #endif
    }

    func checkNow() {
        #if WHEELSEE_UPDATER
        standard?.checkForUpdates(nil)
        #endif
    }

    func setAutomaticChecks(_ enabled: Bool) {
        #if WHEELSEE_UPDATER
        guard let updater = standard?.updater else { return }
        if !enabled { setAutomaticInstall(false) }
        updater.automaticallyChecksForUpdates = enabled
        automaticChecks = updater.automaticallyChecksForUpdates
        #endif
    }

    func setAutomaticInstall(_ enabled: Bool) {
        #if WHEELSEE_UPDATER
        guard let updater = standard?.updater else { return }
        updater.automaticallyDownloadsUpdates = enabled && automaticChecks
        automaticInstall = updater.automaticallyDownloadsUpdates
        #endif
    }
}

#if WHEELSEE_UPDATER
extension WheelSeeUpdater: SPUUpdaterDelegate {
    func feedURLString(for updater: SPUUpdater) -> String? { policy?.feedURL.absoluteString }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate updateItem: SUAppcastItem,
                 updateCheck: SPUUpdateCheck) throws {
        guard updateItem.installationType == "application",
              policy?.accepts(build: updateItem.versionString, fileURL: updateItem.fileURL,
                              contentLength: updateItem.contentLength) == true else {
            throw NSError(domain: "WheelSee.UpdatePolicy", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "The update is not a newer package for this WheelSee architecture."
            ])
        }
    }
}
#endif
