import Foundation

/// UI status reports known process presence separately from actual live
/// route attribution. A process path is not proof of a driver or support.
public struct MouseDriverPresence: Equatable, Sendable {
    public var scanComplete: Bool
    public var optionsPlusCount: Int
    public var openLogiCount: Int

    public init(scanComplete: Bool = false, optionsPlusCount: Int = 0, openLogiCount: Int = 0) {
        self.scanComplete = scanComplete
        self.optionsPlusCount = optionsPlusCount
        self.openLogiCount = openLogiCount
    }

    public var displayName: String {
        guard scanComplete else { return "Driver detection unavailable" }
        if optionsPlusCount > 1 || (optionsPlusCount > 0 && openLogiCount > 0) {
            return "Multiple mouse driver processes detected — ambiguous"
        }
        if optionsPlusCount == 1 { return "Logitech Options+ detected" }
        if openLogiCount > 1 { return "Multiple OpenLogi processes detected — unverified" }
        if openLogiCount == 1 { return "OpenLogi detected — unverified" }
        return "No known third-party driver detected"
    }
}

public struct MouseProfileStatus: Equatable, Sendable {
    public let driver: MouseDriverPresence
    public let liveMode: AttributionMode?
    public let observedMode: AttributionMode?
    public let savedMode: AttributionMode?
    public let horizontalEnabled: Bool
    public let horizontalActive: Bool
    public let verticalAvailable: Bool
    public let verticalEnabled: Bool
    public let verticalArmed: Bool
    public let permissionsReady: Bool

    public init(driver: MouseDriverPresence = .init(), liveMode: AttributionMode? = nil,
                observedMode: AttributionMode? = nil, savedMode: AttributionMode? = nil,
                horizontalEnabled: Bool = false, horizontalActive: Bool = false,
                verticalAvailable: Bool = false, verticalEnabled: Bool = false,
                verticalArmed: Bool = false, permissionsReady: Bool = false) {
        self.driver = driver
        self.liveMode = liveMode
        self.observedMode = observedMode
        self.savedMode = savedMode
        self.horizontalEnabled = horizontalEnabled
        self.horizontalActive = horizontalActive
        self.verticalAvailable = verticalAvailable
        self.verticalEnabled = verticalEnabled
        self.verticalArmed = verticalArmed
        self.permissionsReady = permissionsReady
    }

    public var routeDescription: String {
        if let observedMode, (horizontalActive && liveMode == observedMode)
            || (verticalArmed && observedMode == .hidppThumbWheelCorrelation) {
            switch observedMode {
            case .directSenderID: return "Verified direct hardware input"
            case .hidppThumbWheelCorrelation: return "Verified Options+ input"
            case .boundedHIDCorrelation: return "Verified raw HID correlation"
            }
        }
        guard permissionsReady else { return "Waiting for required access" }
        if let liveMode, horizontalActive {
            return "\(liveMode.displayName) — awaiting current input"
        }
        if verticalArmed { return "Options+ vertical profile armed — awaiting input" }
        if let savedMode {
            return "\(savedMode.displayName) — saved, inactive"
        }
        return "No verified profile; normal scrolling"
    }

    public var horizontalDescription: String {
        if !horizontalEnabled { return "Off" }
        if !permissionsReady { return "Waiting for access" }
        return horizontalActive ? "On" : "Waiting for verified mouse profile"
    }

    public var verticalDescription: String {
        if !verticalEnabled { return verticalAvailable ? "Available, off" : "Not available" }
        if !permissionsReady { return "Waiting for access" }
        return verticalArmed ? "Experimental, armed for full-screen Zoom" : "Waiting for compatible Options+ profile"
    }
}
