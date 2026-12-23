import AppKit
import Combine
import CWheelSeeSPI
import Darwin
import Foundation
import WheelSeeCore

public struct CalibrationProgress: Sendable, Equatable {
    public var isCapturing: Bool = false
    public var targetDevice: DeviceFingerprint?
    public var directSenderMatches: Int = 0
    public var hidCorrelatedMatches: Int = 0
    public var ambiguousEvents: Int = 0
    public var nativeZoomTestSent: Bool = false
    public var nativeZoomUserConfirmed: Bool = false
    public var statusMessage: String = "Select a mouse and roll its horizontal thumbwheel."

    public init() {}
}

private struct EngineStateBundle {
    var engine: ZoomClassifierEngine
    var calibrationAccumulator: CalibrationAccumulator?
    var recentHIDPPSamples: [HIDPPThumbWheelSample] = []
}

/// Main-actor coordinator binding the pure `ZoomClassifierEngine` to the macOS adapters,
/// accessible UI state, permission polling, attended calibration, and safe fail-open shutdown.
@MainActor
public final class WheelSeeController: ObservableObject {
    @Published public private(set) var operationalState: OperationalState = .disabled
    @Published public private(set) var permissions: PermissionSnapshot
    @Published public private(set) var preferences: WheelSeePreferences
    @Published public private(set) var connectedDevices: [DeviceFingerprint] = []
    @Published public private(set) var activeCalibration: SelectedDeviceCalibration?
    @Published public private(set) var counters: ClassificationCounters = ClassificationCounters()
    @Published public private(set) var latencySummary: LatencyHistogram.Summary = LatencyHistogram().summary()
    @Published public private(set) var calibrationProgress = CalibrationProgress()
    @Published public private(set) var lastLoginItemError: String?
    @Published public private(set) var spiSelfCheckPassed: Bool
    @Published public private(set) var senderBridgeAvailable: Bool

    private let engineStorage: LockedBox<EngineStateBundle>
    private let preferencesStore: PreferencesStore
    private var zoomAdapter: NativeZoomAdapter
    private let lifecycleMonitor = SystemLifecycleMonitor()
    private var hidMonitor: HIDDeviceMonitor?
    private var scrollTap: ScrollEventTap?
    private var permissionTimer: Timer?
    private var wakeRecoveryTask: Task<Void, Never>?

    public init(
        preferencesStore: PreferencesStore = PreferencesStore(),
        postLocation: NativeZoomPostLocation? = nil,
        autoStart: Bool = false
    ) {
        self.preferencesStore = preferencesStore
        let loaded = preferencesStore.load()
        let effectiveLocation = postLocation ?? NativeZoomPostLocation(destination: loaded.postDestination)
        self.zoomAdapter = NativeZoomAdapter(postLocation: effectiveLocation)
        // Only allow automatic active re-entry on launch if the user previously completed
        // attended calibration for the same OS/route and left WheelSee enabled; otherwise start disabled.
        var initialPrefs = loaded
        let savedCal = loaded.autoRebindCalibration
        let savedMode = savedCal?.attributionMode
        let modeAllowed = savedMode == .directSenderID || savedMode == .hidppThumbWheelCorrelation
        let routeMatches = savedCal?.postDestination == effectiveLocation.destination
        let osMatches = savedCal?.osVersionString == nil
            || savedCal?.osVersionString == NativeZoomAdapter.currentOSVersionString
        let canAutoRebind = loaded.isEnabled
            && modeAllowed
            && routeMatches
            && osMatches
            && savedCal?.nativeZoomVerified == true
        initialPrefs.isEnabled = canAutoRebind
        initialPrefs.postDestination = effectiveLocation.destination
        initialPrefs.launchAtLogin = LoginItemController.isEnabled
        let requiresIM = canAutoRebind && (savedMode == .hidppThumbWheelCorrelation || savedMode == .boundedHIDCorrelation)
        let perms = PermissionService.currentSnapshot(inputMonitoringRequired: requiresIM)
        let initialEngine = ZoomClassifierEngine(preferences: initialPrefs, permissions: perms)

        self.preferences = initialPrefs
        self.permissions = perms
        self.spiSelfCheckPassed = NativeZoomAdapter.performInMemorySelfCheck()
        self.senderBridgeAvailable = ws_spi_sender_id_available()
        self.engineStorage = LockedBox(
            EngineStateBundle(engine: initialEngine, calibrationAccumulator: nil)
        )
        self.operationalState = initialEngine.operationalState

        if autoStart {
            startServices()
        }
    }

    public func startServices() {
        refreshPermissions()

        if hidMonitor == nil {
            let storage = engineStorage
            let monitor = HIDDeviceMonitor(
                onDevicesChanged: { [weak self] devices in
                    Task { @MainActor [weak self] in
                        self?.handleDevicesChanged(devices)
                    }
                },
                onRawSample: { sample in
                    storage.withLock { bundle in
                        bundle.engine.recordRawHIDSample(sample)
                    }
                },
                onHIDPPSample: { sample in
                    storage.withLock { bundle in
                        bundle.engine.recordHIDPPThumbWheelSample(sample)
                        if bundle.calibrationAccumulator != nil {
                            if bundle.recentHIDPPSamples.count >= 32 {
                                bundle.recentHIDPPSamples.removeFirst()
                            }
                            bundle.recentHIDPPSamples.append(sample)
                        }
                    }
                },
                onHIDPPSlotLinkChanged: { regID, slot, _ in
                    storage.withLock { bundle in
                        bundle.engine.invalidateHIDPPSlot(registryEntryID: regID, deviceIndex: slot)
                    }
                }
            )
            _ = monitor.start()
            self.hidMonitor = monitor
            handleDevicesChanged(monitor.currentDevices())
        }

        lifecycleMonitor.start { [weak self] reason in
            self?.handleInvalidation(reason)
        }

        if permissionTimer == nil {
            let timer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pollHealthAndPermissions()
                }
            }
            timer.tolerance = 1.0
            permissionTimer = timer
        }
    }

    public func stopAllAndQuit() {
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        disableImmediately()
        permissionTimer?.invalidate()
        permissionTimer = nil
        lifecycleMonitor.stop()
        hidMonitor?.stop()
        hidMonitor = nil
        NSApplication.shared.terminate(nil)
    }

    /// Immediate fail-open disable path: tears down event tap, resets transient state,
    /// and restores normal horizontal scrolling without changing OS or driver preferences.
    public func disableImmediately() {
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        scrollTap?.stop()
        scrollTap = nil
        engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
            bundle.engine.invalidate(reason: .userDisabled)
        }
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func setEnabled(_ enabled: Bool) {
        if !enabled {
            disableImmediately()
            return
        }

        refreshPermissions()
        spiSelfCheckPassed = NativeZoomAdapter.performInMemorySelfCheck()
        guard spiSelfCheckPassed else {
            engineStorage.withLock { bundle in
                bundle.engine.invalidate(reason: .nativeRouteFailed)
            }
            syncPublishedState()
            return
        }

        var updated = preferences
        updated.isEnabled = true
        let verifiedDriverPID = Self.resolveUniqueVerifiedOptionsPlusAgentPID()
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
            _ = bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: NativeZoomAdapter.currentOSVersionString,
                verifiedDriverPID: verifiedDriverPID
            )
        }
        syncPublishedState()

        if operationalState.isActive {
            ensureScrollTapRunning(mode: .active)
        } else if !calibrationProgress.isCapturing {
            scrollTap?.stop()
            scrollTap = nil
        }
        preferencesStore.save(preferences)
    }

    public func setDirection(_ direction: ZoomDirection) {
        var updated = preferences
        updated.direction = direction
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
        }
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func setSensitivity(_ sensitivity: Double) {
        var updated = preferences
        updated.sensitivity = DeltaNormalizer.clampSensitivity(sensitivity)
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
        }
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func setPostDestination(_ destination: ZoomPostDestination) {
        guard preferences.postDestination != destination else { return }
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        zoomAdapter = NativeZoomAdapter(postLocation: NativeZoomPostLocation(destination: destination))
        spiSelfCheckPassed = NativeZoomAdapter.performInMemorySelfCheck()
        var updated = preferences
        updated.postDestination = destination
        // Changing the native post destination invalidates prior visual zoom confirmation
        // and clears saved auto-rebind state until fresh attended visual verification succeeds.
        updated.isEnabled = false
        updated.autoRebindCalibration = nil
        scrollTap?.stop()
        scrollTap = nil
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
            bundle.engine.invalidate(reason: .nativeRouteChanged)
        }
        calibrationProgress.nativeZoomTestSent = false
        calibrationProgress.nativeZoomUserConfirmed = false
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func resetCalibration() {
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        scrollTap?.stop()
        scrollTap = nil
        engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
            var updated = bundle.engine.preferences
            updated.isEnabled = false
            bundle.engine.updatePreferences(updated)
            bundle.engine.invalidate(reason: .userChangedDevice)
        }
        calibrationProgress = CalibrationProgress()
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemController.setEnabled(enabled)
            lastLoginItemError = nil
            var updated = preferences
            updated.launchAtLogin = LoginItemController.isEnabled
            engineStorage.withLock { bundle in
                bundle.engine.updatePreferences(updated)
            }
            syncPublishedState()
            preferencesStore.save(preferences)
        } catch {
            lastLoginItemError = error.localizedDescription
        }
    }

    public func selectDevice(_ device: DeviceFingerprint) {
        var updated = preferences
        updated.selectedDeviceKey = device.localSelectionKey
        updated.selectedDeviceDisplayName = device.displayName
        updated.isEnabled = false
        scrollTap?.stop()
        scrollTap = nil
        engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
            bundle.engine.updatePreferences(updated)
        }
        calibrationProgress = CalibrationProgress()
        calibrationProgress.targetDevice = device
        calibrationProgress.statusMessage = "Ready to calibrate \(device.displayName)."
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    // MARK: - Attended calibration flow

    public func beginCalibration(for device: DeviceFingerprint) {
        refreshPermissions()
        refreshConnectedDevicesIfNeeded()
        hidMonitor?.rediscoverHIDPPFeatures()
        guard permissions.accessibilityGranted else {
            calibrationProgress.statusMessage = "Grant Accessibility permission first."
            return
        }

        // Resolve the latest live DeviceFingerprint so reconnected devices (which get
        // fresh IORegistry entry & sender IDs) are never calibrated with stale IDs.
        let liveDevice = connectedDevices.first(where: { $0.registryEntryID == device.registryEntryID })
            ?? connectedDevices.first(where: { $0.localSelectionKey == device.localSelectionKey })
            ?? connectedDevices.first(where: {
                $0.vendorID == device.vendorID
                    && $0.productID == device.productID
                    && $0.transport == device.transport
                    && !$0.isBuiltInOrTrackpad
            })
            ?? device

        // Disable active interception during calibration so normal input is never disrupted.
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        scrollTap?.stop()
        scrollTap = nil

        let hasDuplicateReceivers = connectedDevices.filter {
            !$0.isBuiltInOrTrackpad
                && $0.vendorID == liveDevice.vendorID
                && $0.productID == liveDevice.productID
        }.count > 1

        let verifiedDriverPIDs = Self.resolveVerifiedOptionsPlusAgentPIDs()
        engineStorage.withLock { bundle in
            var prefs = bundle.engine.preferences
            prefs.isEnabled = false
            bundle.engine.updatePreferences(prefs)
            bundle.recentHIDPPSamples.removeAll(keepingCapacity: true)
            bundle.calibrationAccumulator = CalibrationAccumulator(
                targetDevice: liveDevice,
                hasDuplicateVendorProductDevices: hasDuplicateReceivers,
                verifiedDriverPIDs: verifiedDriverPIDs
            )
        }

        calibrationProgress = CalibrationProgress()
        calibrationProgress.isCapturing = true
        calibrationProgress.targetDevice = liveDevice
        calibrationProgress.statusMessage = "Roll ONLY the horizontal thumbwheel on \(liveDevice.displayName) slowly a few times..."

        ensureScrollTapRunning(mode: .listenOnly)
        syncPublishedState()
    }

    /// Stops the listen-only tap after attribution matches are collected without discarding
    /// the recorded calibration accumulator.
    public func stopListening() {
        if !operationalState.isActive {
            scrollTap?.stop()
            scrollTap = nil
        }
        calibrationProgress.isCapturing = false
        if calibrationProgress.directSenderMatches >= 2
            || (calibrationProgress.hidCorrelatedMatches >= 2 && calibrationProgress.ambiguousEvents == 0) {
            calibrationProgress.statusMessage = "Listening stopped. Attribution ready — complete Step 3 to confirm native zoom."
        } else {
            calibrationProgress.statusMessage = "Listening stopped before attribution matched. Click Start Listen-Only Capture to try again."
        }
        syncPublishedState()
    }

    public func cancelCalibration() {
        engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
        }
        if !operationalState.isActive {
            scrollTap?.stop()
            scrollTap = nil
        }
        calibrationProgress.isCapturing = false
        calibrationProgress.statusMessage = "Calibration cancelled."
        syncPublishedState()
    }

    /// Sends a single bounded, modest native Zoom pulse (+2 pixels) during attended
    /// calibration so the user can visually confirm real macOS screen magnification.
    public func runAttendedZoomPulseTest(direction: Int32 = 2) {
        guard spiSelfCheckPassed else {
            calibrationProgress.statusMessage = "Native zoom SPI self-check failed; route unavailable."
            return
        }
        let delta = NormalizedZoomDelta(
            isContinuous: true,
            primaryDelta: direction,
            fixedPtDelta: Double(direction)
        )
        let outcome = zoomAdapter.emit(delta: delta)
        if outcome.succeeded {
            calibrationProgress.nativeZoomTestSent = true
            calibrationProgress.statusMessage = "Sent one modest native zoom pulse. Did your Mac screen magnify?"
        } else {
            calibrationProgress.nativeZoomTestSent = false
            calibrationProgress.statusMessage = outcome.reason ?? "Native zoom pulse failed."
        }
    }

    /// Finalizes calibration ONLY after attribution matched AND user explicitly confirmed
    /// real visible native macOS screen magnification.
    @discardableResult
    public func confirmCalibrationAndEnable(enableImmediately: Bool = true) -> Bool {
        let currentPostDest = preferences.postDestination
        let currentOS = NativeZoomAdapter.currentOSVersionString
        let proposed: SelectedDeviceCalibration? = engineStorage.withLock { bundle in
            guard let acc = bundle.calibrationAccumulator else { return nil }
            return acc.buildProposedCalibration(
                nativeZoomVerified: true,
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                minimumSamples: 2,
                postDestination: currentPostDest,
                osVersionString: currentOS
            )
        }

        guard let cal = proposed else {
            calibrationProgress.statusMessage = "Attribution not yet proven. Roll the selected thumbwheel again without touching other mice or trackpads."
            return false
        }

        scrollTap?.stop()
        scrollTap = nil

        engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
            bundle.engine.applyCalibration(cal)
            if enableImmediately {
                var prefs = bundle.engine.preferences
                prefs.isEnabled = true
                bundle.engine.updatePreferences(prefs)
            }
        }

        calibrationProgress.isCapturing = false
        calibrationProgress.nativeZoomUserConfirmed = true
        calibrationProgress.statusMessage = "Calibrated \(cal.displayName) via \(cal.attributionMode.rawValue)."

        // Re-check permissions immediately so Input Monitoring is enforced if boundedHIDCorrelation was selected.
        refreshPermissions()

        if operationalState.isActive {
            ensureScrollTapRunning(mode: .active)
        }
        preferencesStore.save(preferences)
        return true
    }

    public func refreshPermissions() {
        let previouslyHadIM = permissions.inputMonitoringGranted
        let previouslyAuthorized = permissions.isAuthorizedForActiveTap
        let requiresIM: Bool = engineStorage.withLock { bundle in
            let activeMode = bundle.engine.calibration?.attributionMode
            let savedMode = bundle.engine.preferences.isEnabled
                ? bundle.engine.preferences.autoRebindCalibration?.attributionMode
                : nil
            let effectiveMode = activeMode ?? savedMode
            return effectiveMode == .boundedHIDCorrelation || effectiveMode == .hidppThumbWheelCorrelation
        }
        let perms = PermissionService.currentSnapshot(inputMonitoringRequired: requiresIM)
        let suspended: Bool = engineStorage.withLock { bundle in
            bundle.engine.updatePermissions(perms)
            return bundle.engine.isSuspended
        }
        if suspended {
            scrollTap?.stop()
            scrollTap = nil
            syncPublishedState()
            return
        }
        // Ensure nonexclusive HID monitoring is live whenever Input Monitoring is granted.
        if perms.inputMonitoringGranted, let existingHID = hidMonitor, (!previouslyHadIM || !existingHID.isLiveHIDMonitoring) {
            existingHID.stop()
            _ = existingHID.start()
            handleDevicesChanged(existingHID.currentDevices())
        } else if !previouslyAuthorized && perms.isAuthorizedForActiveTap {
            // Permission transitioned from revoked -> granted: force fresh live device
            // discovery & HID++ rediscovery before attempting to rearm.
            hidMonitor?.rediscoverHIDPPFeatures()
            refreshLiveDeviceSnapshotAndRecover()
        } else {
            refreshConnectedDevicesIfNeeded()
        }
        if !perms.isAuthorizedForActiveTap && !calibrationProgress.isCapturing {
            scrollTap?.stop()
            scrollTap = nil
        } else if perms.isAuthorizedForActiveTap && !calibrationProgress.isCapturing {
            let alreadyHealthy = operationalState.isActive && (scrollTap?.isRunning ?? false)
            if !alreadyHealthy {
                attemptSafeRecoveryIfEligible()
            }
        }
        syncPublishedState()
    }

    // MARK: - Internal event & health coordination

    private func ensureScrollTapRunning(mode: ScrollEventTap.Mode) {
        if let existing = scrollTap, existing.isRunning, existing.mode == mode {
            return
        }
        scrollTap?.stop()
        scrollTap = nil
        let storage = engineStorage
        let tap = ScrollEventTap(
            mode: mode,
            zoomAdapter: zoomAdapter,
            classifyHandler: { snapshot in
                storage.withLock { bundle in
                    bundle.engine.classify(snapshot)
                }
            },
            diagnosticObserver: { [weak self] snapshot in
                let updatedCounts: (direct: Int, hid: Int, ambiguous: Int)? = storage.withLock { bundle in
                    guard var acc = bundle.calibrationAccumulator else { return nil }
                    let recentHID = bundle.engine.hidBuffer.snapshotChronological()
                    let recentHIDPP = bundle.recentHIDPPSamples
                    acc.observe(scroll: snapshot, recentHIDSamples: recentHID, recentHIDPPSamples: recentHIDPP)
                    bundle.calibrationAccumulator = acc
                    return (
                        acc.directSenderMatches,
                        acc.hidCorrelatedMatches + acc.hidppThumbWheelMatches,
                        acc.ambiguousEvents
                    )
                }
                if let updatedCounts {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.calibrationProgress.directSenderMatches = updatedCounts.direct
                        self.calibrationProgress.hidCorrelatedMatches = updatedCounts.hid
                        self.calibrationProgress.ambiguousEvents = updatedCounts.ambiguous
                        if updatedCounts.direct >= 2 {
                            self.calibrationProgress.statusMessage = "Direct sender identity confirmed (\(updatedCounts.direct) events). Test native zoom next."
                        } else if updatedCounts.hid >= 2 && updatedCounts.ambiguous == 0 {
                            self.calibrationProgress.statusMessage = "Bounded HID correlation confirmed (\(updatedCounts.hid) events). Test native zoom next."
                        }
                    }
                }
            },
            tapDisabledHandler: { [weak self] timestampNs in
                let allow = storage.withLock { bundle in
                    bundle.engine.handleTapDisabled(at: timestampNs)
                }
                if !allow {
                    Task { @MainActor [weak self] in
                        self?.scrollTap = nil
                        self?.syncPublishedState()
                    }
                }
                return allow
            },
            emitFailureHandler: { [weak self] _ in
                storage.withLock { bundle in
                    bundle.engine.invalidate(reason: .nativeRouteFailed)
                }
                Task { @MainActor [weak self] in
                    self?.scrollTap?.stop()
                    self?.scrollTap = nil
                    self?.syncPublishedState()
                }
            }
        )
        if tap.start() {
            self.scrollTap = tap
        } else {
            engineStorage.withLock { bundle in
                if bundle.engine.permissions.isAuthorizedForActiveTap {
                    bundle.engine.invalidate(reason: .tapDisabledRepeatedly)
                } else {
                    bundle.engine.invalidate(reason: .permissionRevoked)
                }
            }
            syncPublishedState()
        }
    }

    private func handleDevicesChanged(_ devices: [DeviceFingerprint]) {
        let newIDs = Set(devices.map(\.registryEntryID))
        let currentOS = NativeZoomAdapter.currentOSVersionString
        let verifiedDriverPID = Self.resolveUniqueVerifiedOptionsPlusAgentPID()
        let rebound: Bool = engineStorage.withLock { bundle in
            let existingIDs = Set(bundle.engine.connectedDevices.keys)
            for removed in existingIDs.subtracting(newIDs) {
                bundle.engine.unregisterDevice(registryEntryID: removed)
            }
            for dev in devices {
                bundle.engine.registerDevice(dev)
            }
            return bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: currentOS,
                verifiedDriverPID: verifiedDriverPID
            )
        }
        connectedDevices = devices
        syncPublishedState()
        if operationalState.isActive && (rebound || scrollTap == nil || !(scrollTap?.isRunning ?? false)) {
            ensureScrollTapRunning(mode: .active)
            preferencesStore.save(preferences)
        } else if !operationalState.isActive && !calibrationProgress.isCapturing {
            scrollTap?.stop()
            scrollTap = nil
        }
    }

    private func handleInvalidation(_ reason: InvalidationReason) {
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        scrollTap?.stop()
        scrollTap = nil
        let stillSuspended: Bool = engineStorage.withLock { bundle in
            bundle.calibrationAccumulator = nil
            bundle.recentHIDPPSamples.removeAll(keepingCapacity: true)
            bundle.engine.invalidate(reason: reason)
            return bundle.engine.isSuspended
        }
        syncPublishedState()

        // Never re-arm while asleep or while the macOS login session is inactive.
        guard !stillSuspended else { return }

        // On wake, session activation, or display topology changes, refresh the live
        // device snapshot and attempt safe unambiguous rebind even if the device list
        // did not change across sleep/wake.
        switch reason {
        case .systemWake, .sessionActive, .driverOrTopologyChanged:
            refreshLiveDeviceSnapshotAndRecover()
            if reason == .systemWake || reason == .sessionActive {
                wakeRecoveryTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.refreshLiveDeviceSnapshotAndRecover()
                }
            }
        default:
            break
        }
    }

    /// Re-queries connected devices (live HID monitor or read-only IORegistry) and attempts
    /// safe unambiguous rebind when enabled, active (not suspended), and authorized — even
    /// if the device list stayed identical across sleep/wake or permission re-grant.
    private func refreshLiveDeviceSnapshotAndRecover() {
        let suspended = engineStorage.withLock { $0.engine.isSuspended }
        guard !suspended, !calibrationProgress.isCapturing else { return }
        let liveDevices: [DeviceFingerprint]
        if let monitor = hidMonitor, monitor.isLiveHIDMonitoring {
            liveDevices = monitor.currentDevices()
        } else {
            liveDevices = HIDDeviceMonitor.enumerateConnectedPointingDevicesReadOnly()
        }
        handleDevicesChanged(liveDevices)
    }

    private func attemptSafeRecoveryIfEligible() {
        let currentOS = NativeZoomAdapter.currentOSVersionString
        let verifiedDriverPID = Self.resolveUniqueVerifiedOptionsPlusAgentPID()
        let (suspended, rebound): (Bool, Bool) = engineStorage.withLock { bundle in
            guard !bundle.engine.isSuspended else {
                return (true, false)
            }
            let didRebind = bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: currentOS,
                verifiedDriverPID: verifiedDriverPID
            )
            return (false, didRebind)
        }
        syncPublishedState()
        if suspended {
            scrollTap?.stop()
            scrollTap = nil
            return
        }
        if operationalState.isActive && (rebound || scrollTap == nil || !(scrollTap?.isRunning ?? false)) {
            ensureScrollTapRunning(mode: .active)
            if rebound {
                preferencesStore.save(preferences)
            }
        }
    }

    /// When live IOHIDManager hot-plug monitoring is unavailable (Accessibility-only mode),
    /// refresh the read-only IORegistry device snapshot so USB/Bluetooth disconnect and
    /// reconnect always invalidate stale registry IDs and pick up fresh sender IDs.
    private func refreshConnectedDevicesIfNeeded() {
        guard !(hidMonitor?.isLiveHIDMonitoring ?? false) else { return }
        let discovered = HIDDeviceMonitor.enumerateConnectedPointingDevicesReadOnly()
        if discovered != connectedDevices {
            handleDevicesChanged(discovered)
        }
    }

    private func pollHealthAndPermissions() {
        // Revalidate live Options+ agent provenance if the driver stopped or restarted with a new PID.
        let activeHIDPPPID: Int32? = engineStorage.withLock { bundle in
            guard let cal = bundle.engine.calibration,
                  cal.attributionMode == .hidppThumbWheelCorrelation else {
                return nil
            }
            return cal.verifiedDriverPID
        }
        if let activePID = activeHIDPPPID {
            let livePIDs = Self.resolveVerifiedOptionsPlusAgentPIDs()
            if livePIDs.count != 1 || !livePIDs.contains(activePID) {
                handleInvalidation(.driverOrTopologyChanged)
            }
        }

        refreshPermissions()
        if let tap = scrollTap, tap.recordedEventCount != latencySummary.totalRecorded {
            let nextSummary = tap.latencySummary()
            if nextSummary != latencySummary {
                latencySummary = nextSummary
            }
        }
        syncPublishedState()
    }

    /// Returns the single verified Logitech Options+ agent PID when unambiguous (`count == 1`),
    /// or `nil` when not running or ambiguous (fail open).
    nonisolated internal static func resolveUniqueVerifiedOptionsPlusAgentPID() -> Int32? {
        let pids = resolveVerifiedOptionsPlusAgentPIDs()
        return pids.count == 1 ? pids.first : nil
    }

    /// Verifies that an executable path belongs to the official Logitech Options+ agent
    /// installed under `/Library/Application Support/Logitech(.localized)/LogiOptionsPlus/`.
    nonisolated internal static func isVerifiedOptionsPlusAgentPath(_ path: String) -> Bool {
        let allowedPrefixes = [
            "/Library/Application Support/Logitech.localized/LogiOptionsPlus/",
            "/Library/Application Support/Logitech/LogiOptionsPlus/"
        ]
        guard allowedPrefixes.contains(where: { path.hasPrefix($0) }) else {
            return false
        }
        return path.hasSuffix("/logioptionsplus_agent.app/Contents/MacOS/logioptionsplus_agent")
    }

    /// Off-hot-path helper that enumerates all running PIDs via Darwin `proc_listallpids`
    /// (which returns PID **count**, not byte count), retries on buffer truncation, and
    /// verifies executable paths via `proc_pidpath`.
    /// Used strictly as an additional provenance check alongside genuine HID++ 0x2150
    /// thumbwheel notifications — never sufficient for attribution on its own.
    nonisolated public static func resolveVerifiedOptionsPlusAgentPIDs() -> Set<Int32> {
        enumerateVerifiedOptionsPlusAgentPIDs(
            listPIDs: { buffer, bufferBytes in
                proc_listallpids(buffer, bufferBytes)
            },
            pathForPID: { pid in
                var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
                let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
                guard len > 0 else { return nil }
                return String(cString: pathBuf)
            }
        )
    }

    /// Deterministic, injectable core of `resolveVerifiedOptionsPlusAgentPIDs()` for unit testing
    /// PID-count handling, truncation retries, and agents appearing late in the process table.
    nonisolated internal static func enumerateVerifiedOptionsPlusAgentPIDs(
        listPIDs: (_ buffer: UnsafeMutablePointer<pid_t>?, _ bufferBytes: Int32) -> Int32,
        pathForPID: (_ pid: pid_t) -> String?
    ) -> Set<Int32> {
        let initialCount = listPIDs(nil, 0)
        guard initialCount > 0 else { return [] }

        var capacity = max(64, Int(initialCount) + 64)
        var pids: [pid_t] = []
        var actualCount = 0

        for _ in 0..<3 {
            pids = [pid_t](repeating: 0, count: capacity)
            let byteSize = Int32(clamping: capacity * MemoryLayout<pid_t>.size)
            let count = Int(listPIDs(&pids, byteSize))
            if count <= 0 {
                return []
            }
            actualCount = min(count, capacity)
            if count < capacity {
                break
            }
            capacity *= 2
        }

        var verified: Set<Int32> = []
        for i in 0..<actualCount {
            let pid = pids[i]
            guard pid > 0, let path = pathForPID(pid) else { continue }
            if isVerifiedOptionsPlusAgentPath(path) {
                verified.insert(pid)
            }
        }
        return verified
    }

    private func syncPublishedState() {
        let snap = engineStorage.withLock { bundle in
            (
                bundle.engine.operationalState,
                bundle.engine.permissions,
                bundle.engine.preferences,
                bundle.engine.calibration,
                bundle.engine.counters
            )
        }
        if operationalState != snap.0 { operationalState = snap.0 }
        if permissions != snap.1 { permissions = snap.1 }
        if preferences != snap.2 { preferences = snap.2 }
        if activeCalibration != snap.3 { activeCalibration = snap.3 }
        if counters != snap.4 { counters = snap.4 }
    }
}
