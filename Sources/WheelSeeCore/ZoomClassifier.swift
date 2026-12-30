import Foundation

/// Explicit audit/diagnostic reason why an event passed through untouched.
public enum PassThroughReason: String, Sendable, Equatable, Hashable, CaseIterable {
    case inactiveState
    case missingCalibration
    case nativeRouteUnverified
    case selfGeneratedOriginMarker
    case alreadyNativeZoomOrGestureEvent
    case modifierKeyHeld
    case trackpadOrMomentumPhase
    case verticalOrMixedAxis
    case zeroHorizontalDelta
    case selectedDeviceNotConnected
    case unselectedOrUnknownSender
    case missingSenderWithoutQualifiedHID
    case hidCorrelationNoMatch
    case hidCorrelationAmbiguousConcurrentDevice
    case hidCorrelationSignMismatch
    case duplicateReceiverAmbiguous
    case hidCorrelationConcurrentVerticalActivity
    case hidCorrelationNonContinuousSynthetic
    case hidCorrelationSourceProcessMismatch
    case hidCorrelationGestureBudgetExhausted
    case directSyntheticOverlap
}

/// Deterministic decision produced by `ZoomClassifierEngine.classify(_:)`.
public enum ClassificationDecision: Sendable, Equatable {
    case passThrough(PassThroughReason)
    case emitNativeZoom(NormalizedZoomDelta)
    case absorbSubUnitCarry
}

/// Counters for deterministic verification and qualification reporting (no personal input stored).
public struct ClassificationCounters: Sendable, Equatable {
    public var totalSeen: UInt64 = 0
    public var emittedZoom: UInt64 = 0
    public var absorbedSubUnitCarry: UInt64 = 0
    public var passedThrough: UInt64 = 0
    public var selfEventsIgnored: UInt64 = 0

    public init() {}
}

/// Fixed-capacity circular buffer of recent raw HID wheel samples.
/// Allocates once at initialization; O(1) insert and bounded scan with zero heap allocation
/// in the hot event-tap path.
public struct BoundedHIDRingBuffer: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public var sample: RawHIDWheelSample
        public var consumed: Bool
    }

    private var storage: [Entry?]
    private var writeIndex: Int = 0
    private var count: Int = 0
    public let capacity: Int

    public init(capacity: Int = 32) {
        let cap = max(4, capacity)
        self.capacity = cap
        self.storage = Array(repeating: nil, count: cap)
    }

    public mutating func clear() {
        for i in 0..<capacity {
            storage[i] = nil
        }
        writeIndex = 0
        count = 0
    }

    public mutating func append(_ sample: RawHIDWheelSample) {
        storage[writeIndex] = Entry(sample: sample, consumed: false)
        writeIndex = (writeIndex + 1) % capacity
        if count < capacity {
            count += 1
        }
    }

    /// Returns all currently stored samples in chronological order (used only off hot path
    /// during calibration).
    public func snapshotChronological() -> [RawHIDWheelSample] {
        var result: [RawHIDWheelSample] = []
        result.reserveCapacity(count)
        let start = (writeIndex - count + capacity) % capacity
        for offset in 0..<count {
            let idx = (start + offset) % capacity
            if let entry = storage[idx] {
                result.append(entry.sample)
            }
        }
        return result
    }

    /// Checks whether ANY other device produced HID wheel activity within the silence window.
    public func hasConcurrentOtherDeviceActivity(
        excluding targetRegistryID: UInt64,
        at eventTimestampNs: UInt64,
        silenceWindowNs: UInt64
    ) -> Bool {
        for i in 0..<capacity {
            guard let entry = storage[i] else { continue }
            if entry.sample.registryEntryID == targetRegistryID {
                continue
            }
            let delta = eventTimestampNs >= entry.sample.timestampNs
                ? (eventTimestampNs - entry.sample.timestampNs)
                : (entry.sample.timestampNs - eventTimestampNs)
            if delta <= silenceWindowNs {
                return true
            }
        }
        return false
    }

    /// Finds and marks consumed the most recent unconsumed horizontal raw HID sample
    /// belonging strictly to `targetRegistryID` within `maxAgeNs`.
    public mutating func consumeMatchingHorizontalSample(
        targetRegistryID: UInt64,
        at eventTimestampNs: UInt64,
        maxAgeNs: UInt64
    ) -> RawHIDWheelSample? {
        consumeMatchingSample(targetRegistryID: targetRegistryID, axis: .horizontal,
            at: eventTimestampNs, maxAgeNs: maxAgeNs)
    }

    public mutating func consumeMatchingSample(targetRegistryID: UInt64, axis: HIDWheelAxis,
        at eventTimestampNs: UInt64, maxAgeNs: UInt64) -> RawHIDWheelSample? {
        var bestIndex: Int?
        var bestTimestamp: UInt64 = 0

        for i in 0..<capacity {
            guard let entry = storage[i],
                  !entry.consumed,
                  entry.sample.registryEntryID == targetRegistryID,
                  entry.sample.axis == axis,
                  entry.sample.rawDelta != 0,
                  eventTimestampNs >= entry.sample.timestampNs,
                  (eventTimestampNs - entry.sample.timestampNs) <= maxAgeNs else {
                continue
            }
            if bestIndex == nil || entry.sample.timestampNs >= bestTimestamp {
                bestIndex = i
                bestTimestamp = entry.sample.timestampNs
            }
        }

        guard let idx = bestIndex, var entry = storage[idx] else {
            return nil
        }
        entry.consumed = true
        storage[idx] = entry
        return entry.sample
    }

    /// Checks whether the target device itself produced raw HID vertical wheel activity
    /// within the silence window (used to avoid misattributing unrelated activity).
    public func hasConcurrentVerticalActivity(
        for targetRegistryID: UInt64,
        at eventTimestampNs: UInt64,
        silenceWindowNs: UInt64
    ) -> Bool {
        mostRecentConcurrentVerticalActivity(for: targetRegistryID, at: eventTimestampNs,
                                             silenceWindowNs: silenceWindowNs) != nil
    }

    public func mostRecentConcurrentVerticalActivity(
        for targetRegistryID: UInt64,
        at eventTimestampNs: UInt64,
        silenceWindowNs: UInt64
    ) -> UInt64? {
        var latest: UInt64?
        for i in 0..<capacity {
            guard let entry = storage[i],
                  entry.sample.registryEntryID == targetRegistryID,
                  entry.sample.axis == .vertical else {
                continue
            }
            let delta = eventTimestampNs >= entry.sample.timestampNs
                ? (eventTimestampNs - entry.sample.timestampNs)
                : (entry.sample.timestampNs - eventTimestampNs)
            if delta <= silenceWindowNs {
                latest = max(latest ?? 0, entry.sample.timestampNs)
            }
        }
        return latest
    }
}

/// Pure, deterministic, allocation-free classification and fail-open state machine.
public struct ZoomClassifierEngine: Sendable, Equatable {
    public static let defaultHIDCorrelationWindowNs: UInt64 = 25_000_000 // 25 ms
    public static let defaultOtherDeviceSilenceWindowNs: UInt64 = 50_000_000 // 50 ms
    public static let defaultHIDPPActiveWindowNs: UInt64 = 120_000_000 // 120 ms
    public static let defaultHIDPPPostEndDrainWindowNs: UInt64 = 65_000_000 // 65 ms

    public private(set) var operationalState: OperationalState
    public private(set) var permissions: PermissionSnapshot
    public private(set) var preferences: WheelSeePreferences
    public private(set) var connectedDevices: [UInt64: DeviceFingerprint]
    public private(set) var calibration: SelectedDeviceCalibration?
    public private(set) var hidBuffer: BoundedHIDRingBuffer
    public private(set) var hidppTracker: HIDPPThumbWheelGestureTracker
    public private(set) var normalizer: DeltaNormalizer
    public private(set) var recoveryPolicy: TapRecoveryPolicy
    public private(set) var counters: ClassificationCounters
    public private(set) var isSleeping: Bool = false
    public private(set) var isSessionInactive: Bool = false
    /// Anti-double-zoom timestamps guarding against simultaneous direct + synthetic streams.
    private var lastDirectHorizontalEmitNs: UInt64 = 0
    private var lastSyntheticHorizontalEmitNs: UInt64 = 0
    private var verticalDriverPID: Int32?

    /// Explicit suspension flag preventing periodic recovery from re-arming the tap
    /// while the Mac is asleep or the user's macOS login session is inactive.
    public var isSuspended: Bool {
        isSleeping || isSessionInactive
    }

    public let hidCorrelationWindowNs: UInt64
    public let otherDeviceSilenceWindowNs: UInt64
    public let hidppActiveWindowNs: UInt64
    public let hidppPostEndDrainWindowNs: UInt64

    public init(
        preferences: WheelSeePreferences = WheelSeePreferences(),
        permissions: PermissionSnapshot = PermissionSnapshot(
            accessibilityGranted: false,
            inputMonitoringGranted: false
        ),
        hidCorrelationWindowNs: UInt64 = ZoomClassifierEngine.defaultHIDCorrelationWindowNs,
        otherDeviceSilenceWindowNs: UInt64 = ZoomClassifierEngine.defaultOtherDeviceSilenceWindowNs,
        hidppActiveWindowNs: UInt64 = ZoomClassifierEngine.defaultHIDPPActiveWindowNs,
        hidppPostEndDrainWindowNs: UInt64 = ZoomClassifierEngine.defaultHIDPPPostEndDrainWindowNs
    ) {
        self.preferences = preferences
        self.permissions = permissions
        self.connectedDevices = [:]
        self.calibration = nil
        self.hidBuffer = BoundedHIDRingBuffer(capacity: 32)
        self.hidppTracker = HIDPPThumbWheelGestureTracker(maxTrackedDevices: 8)
        self.normalizer = DeltaNormalizer()
        self.recoveryPolicy = TapRecoveryPolicy()
        self.counters = ClassificationCounters()
        self.hidCorrelationWindowNs = hidCorrelationWindowNs
        self.otherDeviceSilenceWindowNs = otherDeviceSilenceWindowNs
        self.hidppActiveWindowNs = hidppActiveWindowNs
        self.hidppPostEndDrainWindowNs = hidppPostEndDrainWindowNs
        self.operationalState = .disabled
        recomputeOperationalState()
    }

    public mutating func updatePreferences(_ updated: WheelSeePreferences) {
        let wasEnabled = preferences.isEnabled
        let deviceChanged = preferences.selectedDeviceKey != updated.selectedDeviceKey
        let postDestinationChanged = preferences.postDestination != updated.postDestination
        preferences = WheelSeePreferences(
            isEnabled: updated.isEnabled,
            verticalCompatibilityEnabled: updated.verticalCompatibilityEnabled,
            verticalCompatibilityProfile: updated.verticalCompatibilityProfile,
            direction: updated.direction,
            sensitivity: updated.sensitivity,
            launchAtLogin: updated.launchAtLogin,
            selectedDeviceKey: updated.selectedDeviceKey,
            selectedDeviceDisplayName: updated.selectedDeviceDisplayName,
            postDestination: updated.postDestination,
            autoRebindCalibration: updated.autoRebindCalibration,
            verifiedProfiles: updated.verifiedProfiles
        )
        if postDestinationChanged {
            invalidate(reason: .nativeRouteChanged)
        } else if deviceChanged {
            invalidate(reason: .userChangedDevice)
        } else if !updated.isEnabled && wasEnabled {
            normalizer.reset()
            hidBuffer.clear()
            hidppTracker.clear()
            lastDirectHorizontalEmitNs = 0
            lastSyntheticHorizontalEmitNs = 0
            recomputeOperationalState()
        } else {
            normalizer.reset()
            recomputeOperationalState()
        }
    }

    /// Roll back a cancelled attended wizard without reauthorizing stale runtime IDs.
    public mutating func restoreCalibrationPreferences(_ saved: WheelSeePreferences) {
        preferences = saved
        invalidate(reason: .driverOrTopologyChanged)
    }

    public mutating func updatePermissions(_ updated: PermissionSnapshot) {
        let hadAuth = permissions.isReadyForActiveTap
        let lostRaw = permissions.inputMonitoringGranted && !updated.inputMonitoringGranted
        permissions = updated
        if lostRaw {
            hidBuffer.clear()
            hidppTracker.clear()
        }
        if hadAuth && !updated.isReadyForActiveTap {
            invalidate(reason: .permissionRevoked)
        } else {
            recomputeOperationalState()
        }
    }

    public mutating func registerDevice(_ device: DeviceFingerprint) {
        if let previous = connectedDevices[device.registryEntryID], previous != device {
            hidBuffer.clear()
            hidppTracker.clear()
            verticalDriverPID = nil
        } else if connectedDevices[device.registryEntryID] == nil {
            hidBuffer.clear()
            hidppTracker.clear()
            verticalDriverPID = nil
        }
        connectedDevices[device.registryEntryID] = device
        if let cal = calibration, cal.registryEntryID == device.registryEntryID,
           (cal.senderRegistryIDs != device.senderRegistryIDs || device.isBuiltInOrTrackpad) {
            invalidate(reason: .driverOrTopologyChanged)
        } else {
            recomputeOperationalState()
        }
    }

    public mutating func unregisterDevice(registryEntryID: UInt64) {
        if connectedDevices.removeValue(forKey: registryEntryID) != nil {
            hidBuffer.clear()
            hidppTracker.clear()
            verticalDriverPID = nil
        }
        if calibration?.registryEntryID == registryEntryID {
            invalidate(reason: .deviceDisconnected)
        } else {
            recomputeOperationalState()
        }
    }

    private var verifiedDriverContext: VerifiedDriverContext = .unknown

    /// Called off the tap, before selecting permissions and rebind policy.
    /// A changed driver epoch immediately discards all live route evidence.
    /// No profile switch itself activates a route; existing event attribution
    /// must still independently pass on a newly rebound profile.
    public mutating func reconcileVerifiedDriverContext(_ context: VerifiedDriverContext) {
        let epochChanged = context != verifiedDriverContext
        verifiedDriverContext = context
        if epochChanged && preferences.verticalCompatibilityProfile != nil {
            hidBuffer.clear()
            hidppTracker.clear()
            verticalDriverPID = nil
        }
        guard let current = preferences.autoRebindCalibration,
              preferences.verifiedProfiles.contains(where: { $0.attributionMode == .hidppThumbWheelCorrelation })
                || current.attributionMode == .hidppThumbWheelCorrelation else { return }
        let preferred = VerifiedProfileResolver.choose(primary: current, profiles: preferences.verifiedProfiles, driver: context)
        guard epochChanged || (preferred != current.persistedProfile() && calibration != nil) else { return }
        invalidate(reason: .driverOrTopologyChanged)
        if let preferred { preferences.autoRebindCalibration = preferred }
    }

    public mutating func applyCalibration(_ newCalibration: SelectedDeviceCalibration) {
        guard connectedDevices[newCalibration.registryEntryID] != nil else {
            calibration = nil
            normalizer.reset()
            operationalState = .deviceUnavailable(newCalibration.displayName)
            return
        }
        calibration = newCalibration
        preferences.selectedDeviceKey = newCalibration.localSelectionKey
        preferences.selectedDeviceDisplayName = newCalibration.displayName
        let previousProfiles = preferences.verifiedProfiles
        preferences.autoRebindCalibration = newCalibration.supportsAutomaticRebind
            ? newCalibration.persistedProfile() : nil
        preferences.verifiedProfiles = VerifiedProfileResolver.admittedProfiles(
            primary: preferences.autoRebindCalibration, profiles: previousProfiles)
        normalizer.reset()
        hidBuffer.clear()
        hidppTracker.clear()
        lastDirectHorizontalEmitNs = 0
        lastSyntheticHorizontalEmitNs = 0
        recoveryPolicy.reset()
        recomputeOperationalState()
    }

    /// Safely rebinds a previously attended-calibrated mouse to its fresh live IORegistry
    /// entry & DriverKit sender IDs after USB/Bluetooth reconnect, sleep/wake, or app relaunch
    /// — strictly when not suspended, unambiguous, and the native zoom route / OS version matches.
    @discardableResult
    public mutating func tryAutoRebind(
        nowUptimeNs: UInt64,
        currentOSVersion: String? = nil,
        verifiedDriverPID: Int32? = nil
    ) -> Bool {
        guard !isSuspended,
              calibration == nil,
              preferences.isEnabled,
              permissions.isReadyForActiveTap,
              let saved = preferences.autoRebindCalibration,
              saved.nativeZoomVerified,
              saved.postDestination == preferences.postDestination else {
            return false
        }

        if let savedOS = saved.osVersionString,
           let currentOS = currentOSVersion,
           savedOS != currentOS {
            return false
        }

        if verifiedDriverContext != .unknown,
           VerifiedProfileResolver.choose(primary: saved, profiles: preferences.verifiedProfiles,
                                          driver: verifiedDriverContext) != saved.persistedProfile() {
            return false
        }
        var resolvedDriverPID: Int32? = nil
        switch saved.attributionMode {
        case .directSenderID:
            break
        case .hidppThumbWheelCorrelation:
            // Require a freshly verified live driver PID (never fall back to a stale saved PID).
            guard permissions.inputMonitoringGranted, permissions.inputMonitoringReady,
                  saved.hidppDeviceIndex != nil,
                  saved.hidppFeatureIndex != nil,
                  let pid = verifiedDriverPID,
                  pid > 0 else {
                return false
            }
            resolvedDriverPID = pid
        case .boundedHIDCorrelation:
            guard permissions.inputMonitoringGranted, permissions.inputMonitoringReady else { return false }
        }

        let candidates = connectedDevices.values.filter { dev in
            !dev.isBuiltInOrTrackpad
                && dev.vendorID == saved.vendorID
                && dev.productID == saved.productID
                && dev.transport == saved.transport
                && !dev.senderRegistryIDs.isEmpty
        }
        guard !candidates.isEmpty else {
            return false
        }

        let matched: DeviceFingerprint
        if candidates.count == 1 {
            matched = candidates[0]
        } else {
            if saved.attributionMode != .directSenderID {
                return false
            }
            guard saved.locationID != 0 else {
                return false
            }
            let exactLocation = candidates.filter { $0.locationID == saved.locationID }
            guard exactLocation.count == 1 else {
                return false
            }
            matched = exactLocation[0]
        }

        let rebound = SelectedDeviceCalibration(
            registryEntryID: matched.registryEntryID,
            senderRegistryIDs: matched.senderRegistryIDs,
            localSelectionKey: matched.localSelectionKey,
            vendorID: matched.vendorID,
            productID: matched.productID,
            locationID: matched.locationID,
            displayName: matched.displayName,
            transport: matched.transport,
            attributionMode: saved.attributionMode,
            hidToEventSign: saved.hidToEventSign,
            hidppDeviceIndex: saved.hidppDeviceIndex,
            hidppFeatureIndex: saved.hidppFeatureIndex,
            verifiedDriverPID: resolvedDriverPID,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: nowUptimeNs,
            postDestination: saved.postDestination,
            osVersionString: currentOSVersion ?? saved.osVersionString
        )
        applyCalibration(rebound)
        return operationalState.isActive
    }

    public mutating func invalidate(reason: InvalidationReason) {
        normalizer.reset()
        hidBuffer.clear()
        hidppTracker.clear()
        lastDirectHorizontalEmitNs = 0
        lastSyntheticHorizontalEmitNs = 0
        verticalDriverPID = nil

        switch reason {
        case .userDisabled:
            preferences.isEnabled = false
            preferences.verticalCompatibilityEnabled = false
            operationalState = .disabled
        case .userChangedDevice:
            preferences.verticalCompatibilityEnabled = false
            preferences.verticalCompatibilityProfile = nil
            calibration = nil
            preferences.autoRebindCalibration = nil
            preferences.verifiedProfiles = []
            recomputeOperationalState()
        case .deviceDisconnected:
            let name = calibration?.displayName ?? preferences.selectedDeviceDisplayName ?? "Selected mouse"
            calibration = nil
            operationalState = preferences.isEnabled ? .deviceUnavailable(name) : .disabled
        case .systemSleep:
            isSleeping = true
            calibration = nil
            recomputeOperationalState()
        case .systemWake:
            isSleeping = false
            calibration = nil
            recomputeOperationalState()
        case .sessionInactive:
            isSessionInactive = true
            calibration = nil
            recomputeOperationalState()
        case .sessionActive:
            isSessionInactive = false
            calibration = nil
            recomputeOperationalState()
        case .driverOrTopologyChanged:
            calibration = nil
            recomputeOperationalState()
        case .permissionRevoked:
            // Clear stale active calibration on permission revocation so WheelSee
            // rearms only after fresh verified live device identity on re-grant.
            calibration = nil
            recomputeOperationalState()
        case .tapDisabledRepeatedly:
            preferences.isEnabled = false
            preferences.verticalCompatibilityEnabled = false
            operationalState = .error("Event tap disabled repeatedly by macOS; paused safely")
        case .nativeRouteChanged:
            preferences.isEnabled = false
            calibration = nil
            preferences.autoRebindCalibration = nil
            preferences.verifiedProfiles = []
            recomputeOperationalState()
        case .nativeRouteFailed:
            preferences.isEnabled = false
            preferences.autoRebindCalibration = nil
            preferences.verifiedProfiles = []
            if let existing = calibration {
                calibration = SelectedDeviceCalibration(
                    registryEntryID: existing.registryEntryID,
                    senderRegistryIDs: existing.senderRegistryIDs,
                    localSelectionKey: existing.localSelectionKey,
                    vendorID: existing.vendorID,
                    productID: existing.productID,
                    locationID: existing.locationID,
                    displayName: existing.displayName,
                    transport: existing.transport,
                    attributionMode: existing.attributionMode,
                    hidToEventSign: existing.hidToEventSign,
                    hidppDeviceIndex: existing.hidppDeviceIndex,
                    hidppFeatureIndex: existing.hidppFeatureIndex,
                    nativeZoomVerified: false,
                    calibratedAtUptimeNs: existing.calibratedAtUptimeNs,
                    postDestination: existing.postDestination,
                    osVersionString: existing.osVersionString
                )
            }
            operationalState = .routeUnqualified("Native zoom event construction or handoff failed")
        }
    }

    /// Records a tap-disable event from macOS. Returns `true` if re-enabling is permitted,
    /// or `false` if the engine disarmed cleanly.
    public mutating func handleTapDisabled(at timestampNs: UInt64) -> Bool {
        normalizer.reset()
        hidBuffer.clear()
        hidppTracker.clear()
        lastDirectHorizontalEmitNs = 0
        lastSyntheticHorizontalEmitNs = 0
        guard permissions.isReadyForActiveTap else {
            invalidate(reason: .permissionRevoked)
            return false
        }
        if recoveryPolicy.recordDisableEvent(at: timestampNs) {
            return true
        }
        invalidate(reason: .tapDisabledRepeatedly)
        return false
    }

    public mutating func recordRawHIDSample(_ sample: RawHIDWheelSample) {
        hidBuffer.append(sample)
    }

    public mutating func recordHIDPPThumbWheelSample(_ sample: HIDPPThumbWheelSample) {
        // Feature indexes are session-specific. The observer only emits a
        // dynamically resolved 0x2150 sample; never switch the calibrated slot.
        if let cal = calibration,
           cal.attributionMode == .hidppThumbWheelCorrelation,
           cal.registryEntryID == sample.registryEntryID,
           cal.hidppDeviceIndex == sample.deviceIndex,
           cal.hidppFeatureIndex != sample.featureIndex,
           connectedDevices.values.filter({
               !$0.isBuiltInOrTrackpad && $0.vendorID == cal.vendorID && $0.productID == cal.productID
           }).count == 1 {
            let refreshed = SelectedDeviceCalibration(
                registryEntryID: cal.registryEntryID,
                senderRegistryIDs: cal.senderRegistryIDs,
                localSelectionKey: cal.localSelectionKey,
                vendorID: cal.vendorID,
                productID: cal.productID,
                locationID: cal.locationID,
                displayName: cal.displayName,
                transport: cal.transport,
                attributionMode: cal.attributionMode,
                hidToEventSign: cal.hidToEventSign,
                hidppDeviceIndex: cal.hidppDeviceIndex,
                hidppFeatureIndex: sample.featureIndex,
                verifiedDriverPID: cal.verifiedDriverPID,
                nativeZoomVerified: cal.nativeZoomVerified,
                calibratedAtUptimeNs: cal.calibratedAtUptimeNs,
                postDestination: cal.postDestination,
                osVersionString: cal.osVersionString
            )
            calibration = refreshed
            preferences.autoRebindCalibration = refreshed.persistedProfile()
            hidppTracker.invalidateSlot(registryEntryID: sample.registryEntryID, deviceIndex: sample.deviceIndex)
            normalizer.reset()
        }
        hidppTracker.record(sample)
    }

    public mutating func invalidateHIDPPSlot(registryEntryID: UInt64, deviceIndex: UInt8) {
        hidppTracker.invalidateSlot(registryEntryID: registryEntryID, deviceIndex: deviceIndex)
    }

    /// Independent, opt-in compatibility route. Only a previously calibrated
    /// HID++ selected receiver and freshly verified unique Options+ agent qualify.
    public mutating func updateVerticalDriverPID(_ pid: Int32?, currentOSVersion: String? = nil) {
        let verified: Int32?
        if let currentOSVersion,
           let savedOS = preferences.verticalCompatibilityProfile?.osVersionString ?? preferences.autoRebindCalibration?.osVersionString,
           currentOSVersion != savedOS {
            verified = nil
        } else { verified = pid }
        if verticalDriverPID != verified { hidBuffer.clear() }
        verticalDriverPID = verified
    }

    private var verticalCandidateRegistryID: UInt64? {
        // A conflicting driver or unavailable process scan cannot authorize
        // the Logitech route, even with a previously valid saved profile.
        guard verifiedDriverContext != .ambiguous, verifiedDriverContext != .absent,
              verifiedDriverContext != .openLogiCandidate,
              !isSuspended,
              permissions.accessibilityGranted, permissions.inputMonitoringGranted,
              permissions.inputMonitoringReady,
              let pid = verticalDriverPID, pid > 0 else { return nil }
        if let independent = preferences.verticalCompatibilityProfile {
            let candidates = connectedDevices.values.filter { independent.matches($0) }
            guard candidates.count == 1,
                  connectedDevices.values.filter({ $0.vendorID == independent.vendorID
                    && $0.productID == independent.productID && $0.transport == independent.transport
                    && !$0.isBuiltInOrTrackpad }).count == 1 else { return nil }
            return candidates.first?.registryEntryID
        }
        guard let saved = preferences.autoRebindCalibration,
              saved.attributionMode == .hidppThumbWheelCorrelation,
              saved.nativeZoomVerified else { return nil }
        var match: UInt64?
        for device in connectedDevices.values where !device.isBuiltInOrTrackpad
            && device.vendorID == saved.vendorID && device.productID == saved.productID
            && device.transport == saved.transport {
            if match != nil { return nil }
            match = device.registryEntryID
        }
        return match
    }

    private var verticalRegistryID: UInt64? {
        preferences.verticalCompatibilityEnabled ? verticalCandidateRegistryID : nil
    }

    /// Only a previously attended Options+ HID++ calibration with a current
    /// unique device, permissions and verified driver can expose this trial.
    public var isVerticalCompatibilityAvailable: Bool { verticalCandidateRegistryID != nil }
    public var isVerticalCompatibilityReady: Bool { verticalRegistryID != nil }

    public func shouldSampleVerticalGeometry(_ sample: RawHIDWheelSample) -> Bool {
        sample.axis == .vertical && sample.rawDelta != 0
            && verticalRegistryID == sample.registryEntryID
    }

    /// One raw same-device vertical observation authorizes at most one fresh
    /// synthetic driver vertical frame. Unknown/mixed/gesture-tail/momentum
    /// routes are never retargeted. The native adapter still must prove location.
    public mutating func claimVerticalCompatibility(_ snapshot: ScrollEventSnapshot) -> Bool {
        claimVerticalCompatibilitySample(snapshot) != nil
    }

    public mutating func claimVerticalCompatibilitySample(_ snapshot: ScrollEventSnapshot) -> RawHIDWheelSample? {
        guard let pid = verticalDriverPID, snapshot.sourceProcessID == pid,
              let target = verticalRegistryID,
              preferences.verticalCompatibilityProfile != nil || preferences.autoRebindCalibration?.hidppDeviceIndex != nil,
              snapshot.senderID == 0 || connectedDevices[target]?.senderRegistryIDs.contains(snapshot.senderID) == true,
              snapshot.userData != WheelSeeEventConstants.originMarker,
              snapshot.eventTypeField55 != WheelSeeEventConstants.nativeZoomEventType,
              snapshot.eventTypeField55 != WheelSeeEventConstants.gestureEventType,
              snapshot.hasNonZeroVerticalAxis, !snapshot.hasNonZeroHorizontalAxis,
              !snapshot.hasNonZeroTertiaryAxis, !snapshot.modifiers.hasBlockingModifier,
              snapshot.fixedPtAxis1.isFinite, snapshot.fixedPtAxis2.isFinite, snapshot.fixedPtAxis3.isFinite,
              snapshot.momentumPhase == 0, snapshot.scrollPhase == 0 || snapshot.scrollPhase == 1,
              !hidBuffer.hasConcurrentOtherDeviceActivity(excluding: target, at: snapshot.timestampNs,
                  silenceWindowNs: otherDeviceSilenceWindowNs),
              !hidppTracker.hasConcurrentOtherDeviceActivity(excludingRegistryID: target,
                  excludingDeviceIndex: preferences.verticalCompatibilityProfile != nil
                      ? nil : preferences.autoRebindCalibration?.hidppDeviceIndex, at: snapshot.timestampNs,
                  silenceWindowNs: otherDeviceSilenceWindowNs) else { return nil }
        return hidBuffer.consumeMatchingSample(targetRegistryID: target, axis: .vertical,
            at: snapshot.timestampNs, maxAgeNs: hidCorrelationWindowNs)
    }

    public mutating func recomputeOperationalState() {
        if !preferences.isEnabled {
            operationalState = .disabled
            return
        }
        if isSuspended {
            operationalState = .awaitingCalibration
            return
        }
        if !permissions.isAuthorizedForActiveTap {
            operationalState = .permissionRequired(permissions)
            return
        }
        if permissions.requiredMonitoringUnavailable {
            operationalState = .monitoringUnavailable
            return
        }
        guard let cal = calibration else {
            operationalState = .awaitingCalibration
            return
        }
        guard cal.nativeZoomVerified else {
            operationalState = .routeUnqualified("Attended native zoom verification required")
            return
        }
        guard connectedDevices[cal.registryEntryID] != nil else {
            operationalState = .deviceUnavailable(cal.displayName)
            return
        }
        operationalState = .active
    }

    /// Hot-path deterministic event classifier.
    /// Guarantees fail-open behavior on any uncertainty, non-target axis, modifier,
    /// trackpad phase/momentum, self-generated event, or unverified state.
    public mutating func classify(_ snapshot: ScrollEventSnapshot) -> ClassificationDecision {
        counters.totalSeen &+= 1

        // 1. Never recursively process WheelSee's own marked output or native zoom/gesture events.
        if snapshot.userData == WheelSeeEventConstants.originMarker {
            counters.selfEventsIgnored &+= 1
            counters.passedThrough &+= 1
            return .passThrough(.selfGeneratedOriginMarker)
        }
        if snapshot.eventTypeField55 == WheelSeeEventConstants.nativeZoomEventType
            || snapshot.eventTypeField55 == WheelSeeEventConstants.gestureEventType {
            counters.passedThrough &+= 1
            return .passThrough(.alreadyNativeZoomOrGestureEvent)
        }

        // 2. Require explicit active operational state and verified calibration.
        guard operationalState == .active else {
            counters.passedThrough &+= 1
            return .passThrough(.inactiveState)
        }
        guard let cal = calibration else {
            counters.passedThrough &+= 1
            return .passThrough(.missingCalibration)
        }
        guard cal.nativeZoomVerified else {
            counters.passedThrough &+= 1
            return .passThrough(.nativeRouteUnverified)
        }
        guard let liveDevice = connectedDevices[cal.registryEntryID],
              !liveDevice.isBuiltInOrTrackpad else {
            counters.passedThrough &+= 1
            return .passThrough(.selectedDeviceNotConnected)
        }

        // 3. Hard input-isolation exclusions: modifiers, trackpad/momentum phases, vertical/mixed axes.
        if snapshot.modifiers.hasBlockingModifier {
            counters.passedThrough &+= 1
            return .passThrough(.modifierKeyHeld)
        }
        if snapshot.momentumPhase != 0 {
            counters.passedThrough &+= 1
            return .passThrough(.trackpadOrMomentumPhase)
        }
        if snapshot.scrollPhase != 0 {
            let allowSyntheticDriverPhase = cal.attributionMode == .hidppThumbWheelCorrelation
                && snapshot.senderID == 0
                && snapshot.isContinuous
                && (snapshot.scrollPhase == 1 || snapshot.scrollPhase == 2 || snapshot.scrollPhase == 4)
            if !allowSyntheticDriverPhase {
                counters.passedThrough &+= 1
                return .passThrough(.trackpadOrMomentumPhase)
            }
        }
        if snapshot.hasNonZeroVerticalOrTertiaryAxis {
            counters.passedThrough &+= 1
            return .passThrough(.verticalOrMixedAxis)
        }
        guard snapshot.hasNonZeroHorizontalAxis,
              let authoritative = DeltaNormalizer.authoritativeHorizontalDelta(from: snapshot) else {
            counters.passedThrough &+= 1
            return .passThrough(.zeroHorizontalDelta)
        }

        // 4. Positive selected-device attribution (no name/PID/last-active heuristics).
        switch cal.attributionMode {
        case .directSenderID:
            guard cal.matchesSenderID(snapshot.senderID) else {
                counters.passedThrough &+= 1
                return .passThrough(.unselectedOrUnknownSender)
            }

        case .boundedHIDCorrelation:
            guard connectedDevices.values.reduce(into: 0, { count, device in
                if !device.isBuiltInOrTrackpad && device.vendorID == cal.vendorID && device.productID == cal.productID {
                    count += 1
                }
            }) == 1 else {
                counters.passedThrough &+= 1
                return .passThrough(.duplicateReceiverAmbiguous)
            }
            if snapshot.senderID != 0 {
                // If an event DOES carry a positive senderID, it MUST match our selected device.
                guard cal.matchesSenderID(snapshot.senderID) else {
                    counters.passedThrough &+= 1
                    return .passThrough(.unselectedOrUnknownSender)
                }
            } else {
                // Fail open if any other device had concurrent HID wheel activity.
                if hidBuffer.hasConcurrentOtherDeviceActivity(
                    excluding: cal.registryEntryID,
                    at: snapshot.timestampNs,
                    silenceWindowNs: otherDeviceSilenceWindowNs
                ) {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationAmbiguousConcurrentDevice)
                }

                guard let hidSample = hidBuffer.consumeMatchingHorizontalSample(
                    targetRegistryID: cal.registryEntryID,
                    at: snapshot.timestampNs,
                    maxAgeNs: hidCorrelationWindowNs
                ) else {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationNoMatch)
                }

                // Verify sign compatibility against calibrated hidToEventSign.
                let expectedEventPositive = (hidSample.rawDelta > 0) == (cal.hidToEventSign > 0)
                let actualEventPositive = authoritative.value > 0
                if expectedEventPositive != actualEventPositive {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationSignMismatch)
                }
            }

        case .hidppThumbWheelCorrelation:
            if snapshot.senderID != 0 {
                // If an event carries a positive hardware senderID (e.g., driver stopped or
                // trackpad/other mouse), require an exact phaseless match on the selected device
                // AND reject if a synthetic Options+ event was just emitted (prevent double zoom).
                guard snapshot.scrollPhase == 0 && cal.matchesSenderID(snapshot.senderID) else {
                    counters.passedThrough &+= 1
                    return .passThrough(.unselectedOrUnknownSender)
                }
                if lastSyntheticHorizontalEmitNs != 0,
                   snapshot.timestampNs >= lastSyntheticHorizontalEmitNs,
                   (snapshot.timestampNs - lastSyntheticHorizontalEmitNs) <= otherDeviceSilenceWindowNs {
                    counters.passedThrough &+= 1
                    return .passThrough(.directSyntheticOverlap)
                }
                lastDirectHorizontalEmitNs = snapshot.timestampNs
            } else {
                // Reject synthetic stream if a direct hardware event just fired (prevent double zoom).
                if lastDirectHorizontalEmitNs != 0,
                   snapshot.timestampNs >= lastDirectHorizontalEmitNs,
                   (snapshot.timestampNs - lastDirectHorizontalEmitNs) <= otherDeviceSilenceWindowNs {
                    counters.passedThrough &+= 1
                    return .passThrough(.directSyntheticOverlap)
                }
                // Options+ synthetic horizontal scroll is continuous; discrete sender-0 synthetic
                // events from other tools must pass through untouched.
                guard snapshot.isContinuous else {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationNonContinuousSynthetic)
                }
                guard let devIdx = cal.hidppDeviceIndex, let featIdx = cal.hidppFeatureIndex else {
                    counters.passedThrough &+= 1
                    return .passThrough(.missingCalibration)
                }
                // Require independently verified Options+ driver provenance alongside genuine 0x2150
                // evidence so unrelated same-direction continuous sender-0 scrolls fail open.
                guard let expectedPID = cal.verifiedDriverPID,
                      expectedPID > 0,
                      snapshot.sourceProcessID == expectedPID else {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationSourceProcessMismatch)
                }
                // Fail open whenever multiple receivers/devices with the same VID/PID are attached.
                let sameModelCount = connectedDevices.values.reduce(into: 0) { count, dev in
                    if !dev.isBuiltInOrTrackpad && dev.vendorID == cal.vendorID && dev.productID == cal.productID {
                        count += 1
                    }
                }
                if sameModelCount > 1 {
                    counters.passedThrough &+= 1
                    return .passThrough(.duplicateReceiverAmbiguous)
                }
                let silenceWindow = max(otherDeviceSilenceWindowNs, hidppActiveWindowNs)
                if hidBuffer.hasConcurrentOtherDeviceActivity(
                    excluding: cal.registryEntryID,
                    at: snapshot.timestampNs,
                    silenceWindowNs: silenceWindow
                ) || hidppTracker.hasConcurrentOtherDeviceActivity(
                    excludingRegistryID: cal.registryEntryID,
                    excludingDeviceIndex: devIdx,
                    at: snapshot.timestampNs,
                    silenceWindowNs: silenceWindow
                ) {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationAmbiguousConcurrentDevice)
                }
                if let latestVertical = hidBuffer.mostRecentConcurrentVerticalActivity(
                    for: cal.registryEntryID,
                    at: snapshot.timestampNs,
                    silenceWindowNs: otherDeviceSilenceWindowNs
                ), !hidppTracker.canFollowEarlierVerticalActivity(
                    registryEntryID: cal.registryEntryID,
                    deviceIndex: devIdx,
                    featureIndex: featIdx,
                    latestVerticalNs: latestVertical,
                    eventTimestampNs: snapshot.timestampNs,
                    scrollPhase: snapshot.scrollPhase,
                    maxFreshAgeNs: hidCorrelationWindowNs
                ) {
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationConcurrentVerticalActivity)
                }
                switch hidppTracker.consumeIfMatched(
                    registryEntryID: cal.registryEntryID,
                    deviceIndex: devIdx,
                    featureIndex: featIdx,
                    eventTimestampNs: snapshot.timestampNs,
                    eventDelta: authoritative.value,
                    isGestureEndPhase: snapshot.scrollPhase == 4,
                    isGestureBeginPhase: snapshot.scrollPhase == 1,
                    hidToEventSign: cal.hidToEventSign,
                    activeReportWindowNs: hidppActiveWindowNs,
                    postEndDrainWindowNs: hidppPostEndDrainWindowNs
                ) {
                case .matched:
                    lastSyntheticHorizontalEmitNs = snapshot.timestampNs
                case .noActiveGesture:
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationNoMatch)
                case .signMismatch:
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationSignMismatch)
                case .budgetExhausted:
                    counters.passedThrough &+= 1
                    return .passThrough(.hidCorrelationGestureBudgetExhausted)
                }
            }
        }

        // 5. Normalize single authoritative displacement unit.
        switch normalizer.normalize(
            snapshot: snapshot,
            direction: preferences.direction,
            sensitivity: preferences.sensitivity
        ) {
        case .emit(let normalized):
            counters.emittedZoom &+= 1
            return .emitNativeZoom(normalized)
        case .absorbSubUnitCarry:
            counters.absorbedSubUnitCarry &+= 1
            return .absorbSubUnitCarry
        case .zeroInput:
            counters.passedThrough &+= 1
            return .passThrough(.zeroHorizontalDelta)
        }
    }
}
