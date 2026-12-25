import Foundation
import WheelSeeCore

/// Local-only JSON preference store under ~/Library/Application Support/WheelSee/.
/// Never stores hardware serial numbers, input traces, or credentials.
public final class PreferencesStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
            self.fileURL = appSupport
                .appendingPathComponent("WheelSee", isDirectory: true)
                .appendingPathComponent("preferences.json")
        }
    }

    public func load() -> WheelSeePreferences {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(WheelSeePreferences.self, from: data) else {
            return WheelSeePreferences()
        }
        // Always enforce explicit safety bounds on load.
        return WheelSeePreferences(
            isEnabled: decoded.isEnabled,
            direction: decoded.direction,
            sensitivity: decoded.sensitivity,
            launchAtLogin: decoded.launchAtLogin,
            selectedDeviceKey: decoded.selectedDeviceKey,
            selectedDeviceDisplayName: decoded.selectedDeviceDisplayName,
            postDestination: decoded.postDestination,
            autoRebindCalibration: decoded.autoRebindCalibration?.persistedProfile()
        )
    }

    @discardableResult
    public func save(_ preferences: WheelSeePreferences) -> Bool {
        let dir = fileURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var durable = preferences
            durable.autoRebindCalibration = preferences.autoRebindCalibration?.persistedProfile()
            let data = try encoder.encode(durable)
            try data.write(to: fileURL, options: [.atomic])
            return true
        } catch {
            return false
        }
    }
}
