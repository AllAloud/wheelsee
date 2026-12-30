import Foundation

/// Public IOHID authorization result, independent of the CoreGraphics listen check.
public enum HIDListenAccess: String, Sendable, Equatable {
    case granted, denied, unknown
}

/// Read-only authorization and live readiness for the current process, not a
/// remembered System Settings toggle or a previous application's signature.
public struct PermissionSnapshot: Sendable, Equatable {
    public let accessibilityGranted: Bool
    public let cgListenGranted: Bool
    public let hidListenAccess: HIDListenAccess
    public let inputMonitoringRequired: Bool
    public let inputMonitoringReady: Bool

    public var inputMonitoringGranted: Bool {
        cgListenGranted && hidListenAccess == .granted
    }

    public init(accessibilityGranted: Bool, inputMonitoringGranted: Bool,
                inputMonitoringRequired: Bool = false) {
        self.init(accessibilityGranted: accessibilityGranted, cgListenGranted: inputMonitoringGranted,
                  hidListenAccess: inputMonitoringGranted ? .granted : .denied,
                  inputMonitoringRequired: inputMonitoringRequired, inputMonitoringReady: inputMonitoringGranted)
    }

    public init(accessibilityGranted: Bool, cgListenGranted: Bool,
                hidListenAccess: HIDListenAccess, inputMonitoringRequired: Bool = false,
                inputMonitoringReady: Bool = false) {
        self.accessibilityGranted = accessibilityGranted
        self.cgListenGranted = cgListenGranted
        self.hidListenAccess = hidListenAccess
        self.inputMonitoringRequired = inputMonitoringRequired
        self.inputMonitoringReady = inputMonitoringReady && cgListenGranted && hidListenAccess == .granted
    }

    public var isAuthorizedForActiveTap: Bool {
        accessibilityGranted && (!inputMonitoringRequired || inputMonitoringGranted)
    }

    public var isReadyForActiveTap: Bool {
        isAuthorizedForActiveTap && (!inputMonitoringRequired || inputMonitoringReady)
    }

    public var missingAccessibility: Bool { !accessibilityGranted }
    public var missingRequiredInputMonitoring: Bool { inputMonitoringRequired && !inputMonitoringGranted }
    public var requiredMonitoringUnavailable: Bool { inputMonitoringRequired && inputMonitoringGranted && !inputMonitoringReady }
}

/// One noninteractive raw-monitor start per grant/health episode. A failed
/// start never causes an unlimited retry or permission-prompt loop. An explicit
/// repair/recheck can retry; reconnect and grant changes can recover naturally.
public struct InputMonitorRecoveryPolicy: Sendable, Equatable {
    public enum Action: Sendable, Equatable { case none, start, stop }
    private var attempted = false
    private var wasGranted = false

    public init() {}

    public mutating func next(granted: Bool, live: Bool, explicitRetry: Bool = false) -> Action {
        defer { wasGranted = granted }
        if !granted {
            attempted = false
            return live || wasGranted ? .stop : .none
        }
        if live {
            attempted = false
            return .none
        }
        if !attempted || explicitRetry {
            attempted = true
            return .start
        }
        return .none
    }
}

/// User-facing accessible lifecycle state of WheelSee.
public enum OperationalState: Sendable, Equatable {
    case disabled
    case permissionRequired(PermissionSnapshot)
    case awaitingCalibration
    case monitoringUnavailable
    case active
    case deviceUnavailable(String)
    case routeUnqualified(String)
    case error(String)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }

    public var statusTitle: String {
        switch self {
        case .disabled:
            return "Disabled"
        case .permissionRequired:
            return "Permission Required"
        case .awaitingCalibration:
            return "Needs Calibration"
        case .monitoringUnavailable:
            return "Device Monitoring Unavailable"
        case .active:
            return "Active"
        case .deviceUnavailable:
            return "Device Unavailable"
        case .routeUnqualified:
            return "Route Unavailable"
        case .error:
            return "Paused (Error)"
        }
    }

    public var statusDescription: String {
        switch self {
        case .disabled:
            return "WheelSee is turned off. Normal horizontal scrolling passes through unchanged."
        case .permissionRequired(let perms):
            if perms.missingAccessibility && perms.missingRequiredInputMonitoring {
                return "Allow Accessibility and Input Monitoring in System Settings for this version of WheelSee. Normal input is unaffected."
            }
            if perms.missingAccessibility {
                return "Allow Accessibility in System Settings for this version of WheelSee. Normal input is unaffected."
            }
            return "Allow Input Monitoring in System Settings for raw mouse observation. Normal input is unaffected."
        case .monitoringUnavailable:
            return "Permissions are granted, but live mouse monitoring is not ready. Recheck, reconnect your mouse, or quit and reopen WheelSee. Normal input is unaffected."
        case .awaitingCalibration:
            return "Select your mouse and complete calibration before enabling thumbwheel zoom."
        case .active:
            return "Selected thumbwheel controls native macOS Accessibility Zoom. All other input passes through unchanged."
        case .deviceUnavailable(let detail):
            return "Selected mouse unavailable: \(detail). Normal scrolling passes through unchanged."
        case .routeUnqualified(let detail):
            return "Native zoom route unavailable: \(detail). Normal scrolling passes through unchanged."
        case .error(let detail):
            return "WheelSee paused safely: \(detail). Normal scrolling passes through unchanged."
        }
    }
}

/// Reason why live attribution / calibration state was invalidated.
public enum InvalidationReason: String, Sendable, Equatable {
    case systemSleep
    case systemWake
    case sessionInactive
    case sessionActive
    case deviceDisconnected
    case driverOrTopologyChanged
    case permissionRevoked
    case tapDisabledRepeatedly
    case nativeRouteFailed
    case nativeRouteChanged
    case userDisabled
    case userChangedDevice
}

/// Qualified CoreGraphics post tap destination for native Accessibility Zoom events.
/// Selected and confirmed during attended Gate A / calibration.
public enum ZoomPostDestination: String, Codable, Sendable, CaseIterable, Equatable {
    case session
    case hid

    public var displayName: String {
        switch self {
        case .session: return "Session Tap"
        case .hid: return "HID Tap"
        }
    }
}

/// Local-only persisted preferences (never includes serial numbers, telemetry, or credentials).
public struct WheelSeePreferences: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var verticalCompatibilityEnabled: Bool
    public var verticalCompatibilityProfile: VerticalCompatibilityProfile?
    public var direction: ZoomDirection
    public var sensitivity: Double
    public var launchAtLogin: Bool
    public var selectedDeviceKey: String?
    public var selectedDeviceDisplayName: String?
    public var postDestination: ZoomPostDestination
    /// Previously attended-calibrated mouse (no serial numbers) eligible for safe automatic
    /// rebinding after USB/Bluetooth reconnect, sleep/wake, or app relaunch when uniquely connected.
    public var autoRebindCalibration: SelectedDeviceCalibration?
    /// Other attended, durable modes of the same selected physical profile.
    public var verifiedProfiles: [SelectedDeviceCalibration]

    public init(
        isEnabled: Bool = false,
        verticalCompatibilityEnabled: Bool = false,
        verticalCompatibilityProfile: VerticalCompatibilityProfile? = nil,
        direction: ZoomDirection = .normal,
        sensitivity: Double = 1.0,
        launchAtLogin: Bool = false,
        selectedDeviceKey: String? = nil,
        selectedDeviceDisplayName: String? = nil,
        postDestination: ZoomPostDestination = .session,
        autoRebindCalibration: SelectedDeviceCalibration? = nil,
        verifiedProfiles: [SelectedDeviceCalibration] = []
    ) {
        self.isEnabled = isEnabled
        self.verticalCompatibilityEnabled = verticalCompatibilityEnabled
        self.verticalCompatibilityProfile = verticalCompatibilityProfile
        self.direction = direction
        self.sensitivity = DeltaNormalizer.clampSensitivity(sensitivity)
        self.launchAtLogin = launchAtLogin
        self.selectedDeviceKey = selectedDeviceKey
        self.selectedDeviceDisplayName = selectedDeviceDisplayName
        self.postDestination = postDestination
        self.autoRebindCalibration = autoRebindCalibration
        self.verifiedProfiles = VerifiedProfileResolver.admittedProfiles(primary: autoRebindCalibration, profiles: verifiedProfiles)
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case verticalCompatibilityEnabled
        case verticalCompatibilityProfile
        case direction
        case sensitivity
        case launchAtLogin
        case selectedDeviceKey
        case selectedDeviceDisplayName
        case postDestination
        case autoRebindCalibration
        case verifiedProfiles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.verticalCompatibilityEnabled = try c.decodeIfPresent(Bool.self, forKey: .verticalCompatibilityEnabled) ?? false
        self.verticalCompatibilityProfile = try? c.decodeIfPresent(VerticalCompatibilityProfile.self, forKey: .verticalCompatibilityProfile)
        self.direction = try c.decodeIfPresent(ZoomDirection.self, forKey: .direction) ?? .normal
        let rawSens = try c.decodeIfPresent(Double.self, forKey: .sensitivity) ?? 1.0
        self.sensitivity = DeltaNormalizer.clampSensitivity(rawSens)
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? false
        self.selectedDeviceKey = try c.decodeIfPresent(String.self, forKey: .selectedDeviceKey)
        self.selectedDeviceDisplayName = try c.decodeIfPresent(String.self, forKey: .selectedDeviceDisplayName)
        self.postDestination = try c.decodeIfPresent(ZoomPostDestination.self, forKey: .postDestination) ?? .session
        self.autoRebindCalibration = try? c.decodeIfPresent(SelectedDeviceCalibration.self, forKey: .autoRebindCalibration)
        let profiles = (try? c.decodeIfPresent([SelectedDeviceCalibration].self, forKey: .verifiedProfiles)) ?? []
        self.verifiedProfiles = VerifiedProfileResolver.admittedProfiles(primary: self.autoRebindCalibration, profiles: profiles)
    }
}

/// Bounded tap-recovery tracker so repeated OS tap disables fail open and disarm cleanly
/// instead of spinning in a re-enable loop.
public struct TapRecoveryPolicy: Sendable, Equatable {
    public let maxAttemptsInWindow: Int
    public let windowNs: UInt64
    private var attemptTimestampsNs: [UInt64] = []

    public init(maxAttemptsInWindow: Int = 5, windowNs: UInt64 = 10_000_000_000) {
        self.maxAttemptsInWindow = max(1, maxAttemptsInWindow)
        self.windowNs = windowNs
    }

    public mutating func reset() {
        attemptTimestampsNs.removeAll(keepingCapacity: true)
    }

    /// Returns `true` if a safe bounded re-enable attempt is permitted, or `false` if the
    /// retry budget is exhausted and the engine must disarm and surface an error state.
    public mutating func recordDisableEvent(at timestampNs: UInt64) -> Bool {
        let cutoff = timestampNs > windowNs ? (timestampNs - windowNs) : 0
        attemptTimestampsNs.removeAll { $0 < cutoff }
        attemptTimestampsNs.append(timestampNs)
        return attemptTimestampsNs.count <= maxAttemptsInWindow
    }
}

/// Pure calibration observation helper for determining whether a selected mouse
/// supports direct sender identity or bounded nonexclusive HID correlation.
public struct CalibrationAccumulator: Sendable, Equatable {
    public let targetDevice: DeviceFingerprint
    public let hasDuplicateVendorProductDevices: Bool
    public private(set) var directSenderMatches: Int = 0
    public private(set) var hidCorrelatedMatches: Int = 0
    public private(set) var hidppThumbWheelMatches: Int = 0
    public private(set) var hidSameSignCount: Int = 0
    public private(set) var hidOppositeSignCount: Int = 0
    public private(set) var hidppSameSignCount: Int = 0
    public private(set) var hidppOppositeSignCount: Int = 0
    public private(set) var discoveredHIDPPDeviceIndex: UInt8?
    public private(set) var discoveredHIDPPFeatureIndex: UInt8?
    /// Verified live driver PID observed on correlated Options+ events (optional extra provenance filter).
    public private(set) var observedDriverPID: Int32?
    public private(set) var ambiguousEvents: Int = 0
    private var preDiscoveryGraceCount: Int = 0
    /// Optional set of live verified Options+ agent PIDs (populated off the hot path on macOS).
    /// When non-empty, `hidppThumbWheelCorrelation` requires `scroll.sourceProcessID` to match.
    public let verifiedDriverPIDs: Set<Int32>
    public let correlationWindowNs: UInt64
    public let hidppCorrelationWindowNs: UInt64

    public init(
        targetDevice: DeviceFingerprint,
        hasDuplicateVendorProductDevices: Bool = false,
        verifiedDriverPIDs: Set<Int32> = [],
        correlationWindowNs: UInt64 = 25_000_000,
        hidppCorrelationWindowNs: UInt64 = 120_000_000
    ) {
        self.targetDevice = targetDevice
        self.hasDuplicateVendorProductDevices = hasDuplicateVendorProductDevices
        self.verifiedDriverPIDs = verifiedDriverPIDs
        self.correlationWindowNs = correlationWindowNs
        self.hidppCorrelationWindowNs = hidppCorrelationWindowNs
    }

    public mutating func observe(
        scroll: ScrollEventSnapshot,
        recentHIDSamples: [RawHIDWheelSample],
        recentHIDPPSamples: [HIDPPThumbWheelSample] = []
    ) {
        guard scroll.hasNonZeroHorizontalAxis,
              !scroll.hasNonZeroVerticalOrTertiaryAxis,
              !scroll.modifiers.hasBlockingModifier,
              scroll.momentumPhase == 0,
              scroll.userData != WheelSeeEventConstants.originMarker,
              scroll.eventTypeField55 != WheelSeeEventConstants.nativeZoomEventType,
              scroll.eventTypeField55 != WheelSeeEventConstants.gestureEventType else {
            return
        }

        if scroll.senderID != 0 {
            // Trackpad and hardware gesture events carry a non-zero senderID and non-zero phase;
            // ignore phased events here so trackpad swipes never pollute mouse calibration.
            guard scroll.scrollPhase == 0 else { return }
            if targetDevice.matchesSenderID(scroll.senderID) {
                directSenderMatches += 1
            } else {
                ambiguousEvents += 1
            }
            return
        }

        // senderID == 0: check for concurrent activity from any other pointing device.
        let otherSilenceWindow = max(correlationWindowNs * 2, hidppCorrelationWindowNs)
        let otherDeviceActive = recentHIDSamples.contains { sample in
            sample.registryEntryID != targetDevice.registryEntryID
                && scroll.timestampNs >= sample.timestampNs
                && (scroll.timestampNs - sample.timestampNs) <= otherSilenceWindow
        } || recentHIDPPSamples.contains { sample in
            sample.registryEntryID != targetDevice.registryEntryID
                && scroll.timestampNs >= sample.timestampNs
                && (scroll.timestampNs - sample.timestampNs) <= otherSilenceWindow
        }
        if otherDeviceActive {
            ambiguousEvents += 1
            return
        }

        // Check for concurrent vertical wheel activity on the target device itself.
        let targetVerticalActive = recentHIDSamples.contains { sample in
            sample.registryEntryID == targetDevice.registryEntryID
                && sample.axis == .vertical
                && scroll.timestampNs >= sample.timestampNs
                && (scroll.timestampNs - sample.timestampNs) <= (correlationWindowNs * 2)
        }
        if targetVerticalActive {
            ambiguousEvents += 1
            return
        }

        // 1. Prefer strict 1:1 raw HID horizontal AC Pan match (phaseless).
        if scroll.scrollPhase == 0,
           let sample = recentHIDSamples.last(where: { sample in
               sample.registryEntryID == targetDevice.registryEntryID
                   && sample.axis == .horizontal
                   && sample.rawDelta != 0
                   && scroll.timestampNs >= sample.timestampNs
                   && (scroll.timestampNs - sample.timestampNs) <= correlationWindowNs
           }),
           let auth = DeltaNormalizer.authoritativeHorizontalDelta(from: scroll) {
            hidCorrelatedMatches += 1
            let sameSign = (sample.rawDelta > 0 && auth.value > 0) || (sample.rawDelta < 0 && auth.value < 0)
            if sameSign {
                hidSameSignCount += 1
            } else {
                hidOppositeSignCount += 1
            }
            return
        }

        // 2. Qualified Logi Options+ coexistence: match continuous sender-0 horizontal scroll
        //    against a genuine decoded HID++ 2.0 `0x2150` thumbwheel rotation notification
        //    for the selected device AND independently verified Options+ event provenance.
        let isAllowedSyntheticPhase = scroll.scrollPhase == 0
            || scroll.scrollPhase == 1
            || scroll.scrollPhase == 2
            || scroll.scrollPhase == 4
        // Strictly require an independently verified Options+ agent PID; never accept an
        // arbitrary positive PID when verified agent discovery is empty.
        let provenanceMatches = scroll.sourceProcessID > 0 && verifiedDriverPIDs.contains(scroll.sourceProcessID)
        if !hasDuplicateVendorProductDevices,
           scroll.isContinuous,
           isAllowedSyntheticPhase,
           provenanceMatches,
           let sample = recentHIDPPSamples.last(where: { sample in
               sample.registryEntryID == targetDevice.registryEntryID
                   && sample.delta != 0
                   && scroll.timestampNs >= sample.timestampNs
                   && (scroll.timestampNs - sample.timestampNs) <= (hidppCorrelationWindowNs + 65_000_000)
           }),
           let auth = DeltaNormalizer.authoritativeHorizontalDelta(from: scroll) {
            // Ensure all observed 0x2150 notifications come from one consistent (deviceIndex, featureIndex)
            // and one consistent Options+ driver PID.
            if let existingSlot = discoveredHIDPPDeviceIndex,
               let existingFeature = discoveredHIDPPFeatureIndex,
               (existingSlot != sample.deviceIndex || existingFeature != sample.featureIndex) {
                ambiguousEvents += 1
                return
            }
            if let existingPID = observedDriverPID, existingPID != scroll.sourceProcessID {
                ambiguousEvents += 1
                return
            }
            discoveredHIDPPDeviceIndex = sample.deviceIndex
            discoveredHIDPPFeatureIndex = sample.featureIndex
            observedDriverPID = scroll.sourceProcessID
            hidppThumbWheelMatches += 1
            let sameSign = (sample.delta > 0 && auth.value > 0) || (sample.delta < 0 && auth.value < 0)
            if sameSign {
                hidppSameSignCount += 1
            } else {
                hidppOppositeSignCount += 1
            }
            return
        }

        // Ignore unmatched trailing gesture-end frames (phase == 4) or at most 2 initial frames
        // arriving before lazy HID++ discovery completes; genuine conflicts or missing HID++
        // samples always surface as ambiguousEvents.
        if scroll.scrollPhase == 4 && hidppThumbWheelMatches > 0 {
            return
        }
        if hidppThumbWheelMatches == 0 && preDiscoveryGraceCount < 2 && !hasDuplicateVendorProductDevices && scroll.isContinuous && isAllowedSyntheticPhase {
            preDiscoveryGraceCount += 1
            return
        }

        ambiguousEvents += 1
    }

    public func buildProposedCalibration(
        nativeZoomVerified: Bool,
        nowUptimeNs: UInt64,
        minimumSamples: Int = 2,
        postDestination: ZoomPostDestination = .session,
        osVersionString: String? = nil
    ) -> SelectedDeviceCalibration? {
        if directSenderMatches >= minimumSamples {
            return SelectedDeviceCalibration(
                registryEntryID: targetDevice.registryEntryID,
                senderRegistryIDs: targetDevice.senderRegistryIDs,
                localSelectionKey: targetDevice.localSelectionKey,
                vendorID: targetDevice.vendorID,
                productID: targetDevice.productID,
                locationID: targetDevice.locationID,
                displayName: targetDevice.displayName,
                transport: targetDevice.transport,
                attributionMode: .directSenderID,
                hidToEventSign: 1,
                nativeZoomVerified: nativeZoomVerified,
                calibratedAtUptimeNs: nowUptimeNs,
                postDestination: postDestination,
                osVersionString: osVersionString
            )
        }
        if hidCorrelatedMatches >= minimumSamples && ambiguousEvents == 0 {
            let sign = hidSameSignCount >= hidOppositeSignCount ? 1 : -1
            return SelectedDeviceCalibration(
                registryEntryID: targetDevice.registryEntryID,
                senderRegistryIDs: targetDevice.senderRegistryIDs,
                localSelectionKey: targetDevice.localSelectionKey,
                vendorID: targetDevice.vendorID,
                productID: targetDevice.productID,
                locationID: targetDevice.locationID,
                displayName: targetDevice.displayName,
                transport: targetDevice.transport,
                attributionMode: .boundedHIDCorrelation,
                hidToEventSign: sign,
                nativeZoomVerified: nativeZoomVerified,
                calibratedAtUptimeNs: nowUptimeNs,
                postDestination: postDestination,
                osVersionString: osVersionString
            )
        }
        if !hasDuplicateVendorProductDevices,
           hidppThumbWheelMatches >= minimumSamples,
           ambiguousEvents == 0,
           let devIdx = discoveredHIDPPDeviceIndex,
           let featIdx = discoveredHIDPPFeatureIndex {
            // Require clear majority sign agreement (>= 75%) so a single Options+ smoothing
            // frame overlapping a direction reversal during calibration doesn't block setup,
            // while uncorrelated 50/50 noise is still rejected.
            let totalSignSamples = hidppSameSignCount + hidppOppositeSignCount
            let dominantSignSamples = max(hidppSameSignCount, hidppOppositeSignCount)
            guard totalSignSamples >= minimumSamples, dominantSignSamples * 4 >= totalSignSamples * 3 else {
                return nil
            }
            let sign = hidppSameSignCount >= hidppOppositeSignCount ? 1 : -1
            return SelectedDeviceCalibration(
                registryEntryID: targetDevice.registryEntryID,
                senderRegistryIDs: targetDevice.senderRegistryIDs,
                localSelectionKey: targetDevice.localSelectionKey,
                vendorID: targetDevice.vendorID,
                productID: targetDevice.productID,
                locationID: targetDevice.locationID,
                displayName: targetDevice.displayName,
                transport: targetDevice.transport,
                attributionMode: .hidppThumbWheelCorrelation,
                hidToEventSign: sign,
                hidppDeviceIndex: devIdx,
                hidppFeatureIndex: featIdx,
                verifiedDriverPID: observedDriverPID,
                nativeZoomVerified: nativeZoomVerified,
                calibratedAtUptimeNs: nowUptimeNs,
                postDestination: postDestination,
                osVersionString: osVersionString
            )
        }
        return nil
    }
}
