import Foundation

/// Local, non-authoritative navigation intent for an interrupted setup. Actual
/// permissions and device identity must always be checked again on resume.
public struct SetupCheckpoint: Codable, Equatable, Sendable {
    public enum Stage: Int, CaseIterable, Sendable {
        case chooseMouse, accessibility, inputMonitoring, nativeZoom, rollWheel, tryZoom, done
    }

    public var selectedDeviceKey: String?
    public var inputMonitoringSkipped: Bool
    public var nativeZoomAcknowledged: Bool

    public init(selectedDeviceKey: String? = nil, inputMonitoringSkipped: Bool = false,
                nativeZoomAcknowledged: Bool = false) {
        self.selectedDeviceKey = selectedDeviceKey
        self.inputMonitoringSkipped = inputMonitoringSkipped
        self.nativeZoomAcknowledged = nativeZoomAcknowledged
    }

    /// No authorization or capture completion can be restored from this file.
    public func nextStage(deviceIsAvailable: Bool, permissions: PermissionSnapshot) -> Stage {
        guard selectedDeviceKey != nil, deviceIsAvailable else { return .chooseMouse }
        if !permissions.accessibilityGranted { return .accessibility }
        if !permissions.inputMonitoringGranted && !inputMonitoringSkipped { return .inputMonitoring }
        if !nativeZoomAcknowledged { return .nativeZoom }
        return .rollWheel
    }
}
