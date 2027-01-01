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
    public var attributionReady: Bool = false
    public var nativeZoomTestSent: Bool = false
    public var nativeZoomUserConfirmed: Bool = false
    public var statusMessage: String = "Select a mouse and roll its horizontal thumbwheel."

    public init() {}
}

private struct EngineStateBundle {
    var engine: ZoomClassifierEngine
    var calibrationAccumulator: CalibrationAccumulator?
    var verticalSetupAccumulator: VerticalSetupAccumulator?
    var recentHIDPPSamples: [HIDPPThumbWheelSample] = []
    var calibrationGeneration: UInt64 = 0
    var lastRecoverySignalNs: UInt64 = 0
    var lastHorizontalPassThroughReason: PassThroughReason?
    var routingInputEvidence: ScrollRoutingDiagnostics?
    var routingEvidenceDeadlineNs: UInt64 = 0
    var lastObservedCalibration: SelectedDeviceCalibration?
    var lastObservedVerticalPID: Int32?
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
    @Published public private(set) var lastHorizontalPassThroughReason: PassThroughReason?
    @Published public private(set) var verticalCompatibilityActive = false
    @Published public private(set) var verticalCompatibilityAvailable = false
    @Published public private(set) var verticalCompatibilityGeometryStatus = "Waiting for verified vertical input."
    @Published public private(set) var verticalSetupRequested = false
    @Published public private(set) var verticalSetupCapturing = false
    @Published public private(set) var verticalSetupPositive = 0
    @Published public private(set) var verticalSetupNegative = 0
    @Published public private(set) var verticalSetupMessage = ""
    public var verticalSetupReady: Bool { verticalSetupPositive >= 2 && verticalSetupNegative >= 2 }
    public var verticalSetupCandidate: DeviceFingerprint? {
        guard driverPresence.scanComplete, driverPresence.optionsPlusCount == 1,
              driverPresence.openLogiCount == 0 else { return nil }
        let candidates = connectedDevices.filter { VerticalCompatibilityProfile.isEligible($0) }
        return candidates.count == 1 ? candidates[0] : nil
    }
    @Published public private(set) var driverPresence = MouseDriverPresence()
    @Published public private(set) var mouseProfileStatus = MouseProfileStatus()
    @Published public private(set) var routingDiagnosticsActive = false
    @Published public private(set) var routingDiagnosticsReport: ScrollRoutingDiagnostics?
    @Published public private(set) var latencySummary: LatencyHistogram.Summary = LatencyHistogram().summary()
    @Published public private(set) var calibrationProgress = CalibrationProgress()
    @Published public private(set) var lastLoginItemError: String?
    @Published public private(set) var spiSelfCheckPassed: Bool
    @Published public private(set) var senderBridgeAvailable: Bool
    @Published public private(set) var executableReplaced = false

    public var needsVerticalAccess: Bool {
        (verticalSetupRequested || preferences.verticalCompatibilityEnabled)
            && (!permissions.inputMonitoringGranted || !permissions.inputMonitoringReady)
    }

    public var needsPermissionRecovery: Bool {
        !executableReplaced && (((preferences.isEnabled || preferences.verticalCompatibilityEnabled)
            && (!permissions.isAuthorizedForActiveTap || permissions.requiredMonitoringUnavailable))
            || needsVerticalAccess)
    }

    private var anyRouteReady: Bool {
        !executableReplaced && engineStorage.withLock { $0.engine.operationalState.isActive || $0.engine.isVerticalCompatibilityReady }
    }

    public var statusTitleForUI: String {
        if executableReplaced { return "Reopen WheelSee" }
        if needsPermissionRecovery {
            return permissions.inputMonitoringGranted && permissions.isAuthorizedForActiveTap ? "Device Monitoring Unavailable" : "Permission Required"
        }
        if operationalState == .awaitingCalibration, preferences.autoRebindCalibration != nil {
            return "Waiting for Mouse"
        }
        return operationalState.statusTitle
    }

    public var statusDescriptionForUI: String {
        if executableReplaced {
            return "The app changed on disk. Scroll interception stopped. Quit and reopen the current app to restore access."
        }
        if needsPermissionRecovery {
            if needsVerticalAccess && permissions.isReadyForActiveTap {
                return "Logitech compatibility needs Input Monitoring. A verified direct thumbwheel route can remain available."
            }
            return permissions.isAuthorizedForActiveTap
                ? OperationalState.monitoringUnavailable.statusDescription
                : OperationalState.permissionRequired(permissions).statusDescription
        }
        if let saved = preferences.autoRebindCalibration,
           let version = saved.osVersionString, version != NativeZoomAdapter.currentOSVersionString {
            return "macOS changed. Verify screen zoom once more before enabling."
        }
        if operationalState == .awaitingCalibration, let saved = preferences.autoRebindCalibration {
            return "Calibration saved for \(saved.displayName). Reconnecting safely; normal scrolling is unaffected."
        }
        return operationalState.statusDescription
    }

    private let engineStorage: LockedBox<EngineStateBundle>
    private let verticalGeometry = VerticalZoomGeometrySampler()
    private let preferencesStore: PreferencesStore
    private var zoomAdapter: NativeZoomAdapter
    private let lifecycleMonitor = SystemLifecycleMonitor()
    private let executableGuard = RunningExecutableGuard.runningApp()
    private var executableWatcher: DispatchSourceFileSystemObject?
    private var hidMonitor: HIDDeviceMonitor?
    private var inputMonitorRecovery = InputMonitorRecoveryPolicy()
    private var scrollTap: ScrollEventTap?
    private var annotatedDiagnosticTap: ScrollEventTap?
    private var annotatedEvidence: LockedBox<AnnotatedScrollEvidence>?
    private var annotatedDiagnosticDriverPID: Int32?
    private var routingDiagnosticTimeout: Task<Void, Never>?
    private var permissionTimer: Timer?
    private var isTerminating = false
    private var wakeRecoveryTask: Task<Void, Never>?
    private var preferencesBeforeCalibration: WheelSeePreferences?
    private var recoveryTask: Task<Void, Never>?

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
        let modeAllowed = savedCal?.supportsAutomaticRebind == true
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
        let requiresIM = (loaded.verticalCompatibilityEnabled && loaded.verticalCompatibilityProfile != nil)
            || ((canAutoRebind || loaded.verticalCompatibilityEnabled)
                && (savedMode == .hidppThumbWheelCorrelation || savedMode == .boundedHIDCorrelation))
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
        guard !isTerminating, checkRunningExecutable() else { return }
        if executableWatcher == nil {
            executableWatcher = executableGuard?.makeWatcher { [weak self] in
                Task { @MainActor [weak self] in _ = self?.checkRunningExecutable() }
            }
        }
        refreshPermissions()

        if hidMonitor == nil {
            let storage = engineStorage
            let geometry = verticalGeometry
            let monitor = HIDDeviceMonitor(
                onDevicesChanged: { [weak self] devices in
                    Task { @MainActor [weak self] in
                        self?.handleDevicesChanged(devices)
                    }
                },
                onRawSample: { sample in
                    let shouldSample = storage.withLock { bundle -> Bool in
                        bundle.engine.recordRawHIDSample(sample)
                        if bundle.routingInputEvidence != nil,
                           DispatchTime.now().uptimeNanoseconds < bundle.routingEvidenceDeadlineNs,
                           bundle.engine.calibration?.registryEntryID == sample.registryEntryID,
                           sample.rawDelta != 0 {
                            if sample.axis == .horizontal {
                                bundle.routingInputEvidence?.selectedHIDHorizontal &+= 1
                            } else {
                                bundle.routingInputEvidence?.selectedHIDVertical &+= 1
                            }
                        }
                        return bundle.engine.shouldSampleVerticalGeometry(sample)
                    }
                    if shouldSample { geometry.request(sample) }
                },
                onHIDPPSample: { [weak self] sample in
                    let shouldRecover = storage.withLock { bundle -> Bool in
                        bundle.engine.recordHIDPPThumbWheelSample(sample)
                        if bundle.routingInputEvidence != nil,
                           DispatchTime.now().uptimeNanoseconds < bundle.routingEvidenceDeadlineNs,
                           let cal = bundle.engine.calibration,
                           cal.registryEntryID == sample.registryEntryID,
                           cal.hidppDeviceIndex == sample.deviceIndex,
                           cal.hidppFeatureIndex == sample.featureIndex {
                            bundle.routingInputEvidence?.selectedHIDPPReports &+= 1
                            if sample.delta != 0 { bundle.routingInputEvidence?.selectedHIDPPRotations &+= 1 }
                        }
                        if bundle.calibrationAccumulator != nil {
                            if bundle.recentHIDPPSamples.count >= 32 {
                                bundle.recentHIDPPSamples.removeFirst()
                            }
                            bundle.recentHIDPPSamples.append(sample)
                        }
                        guard bundle.calibrationAccumulator == nil,
                              bundle.engine.preferences.isEnabled,
                              bundle.engine.calibration == nil,
                              !bundle.engine.isSuspended,
                              let saved = bundle.engine.preferences.autoRebindCalibration,
                              saved.attributionMode == .hidppThumbWheelCorrelation,
                              saved.hidppDeviceIndex == sample.deviceIndex,
                              sample.timestampNs >= bundle.lastRecoverySignalNs,
                              sample.timestampNs - bundle.lastRecoverySignalNs >= 500_000_000 else { return false }
                        bundle.lastRecoverySignalNs = sample.timestampNs
                        return true
                    }
                    if shouldRecover {
                        Task { @MainActor [weak self] in self?.attemptSafeRecoveryIfEligible() }
                    }
                },
                onHIDPPSlotLinkChanged: { regID, slot, _ in
                    storage.withLock { bundle in
                        bundle.engine.invalidateHIDPPSlot(registryEntryID: regID, deviceIndex: slot)
                    }
                }
            )
            self.hidMonitor = monitor
            refreshPermissions()
            refreshConnectedDevicesIfNeeded()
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
        scheduleRecoveryIfNeeded()
    }

    public func stopAllAndQuit() {
        prepareForTermination()
        NSApplication.shared.terminate(nil)
    }

    /// Also called for updater/system-initiated termination. Never touches TCC.
    public func prepareForTermination() {
        guard !isTerminating else { return }
        isTerminating = true
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        recoveryTask?.cancel()
        recoveryTask = nil
        if let previous = preferencesBeforeCalibration {
            preferencesBeforeCalibration = nil
            engineStorage.withLock { bundle in
                bundle.calibrationAccumulator = nil
                bundle.engine.restoreCalibrationPreferences(previous)
            }
            syncPublishedState()
        }
        // Quit ends all live interception immediately, but keeps the user's saved
        // enabled/disabled choice so Launch at Login can resume after restart.
        stopScrollTap()
        preferencesStore.save(preferences)
        permissionTimer?.invalidate()
        permissionTimer = nil
        executableWatcher?.cancel()
        executableWatcher = nil
        lifecycleMonitor.stop()
        hidMonitor?.stop()
        hidMonitor = nil
    }

    /// Immediate fail-open disable path: tears down event tap, resets transient state,
    /// and restores normal horizontal scrolling without changing OS or driver preferences.
    public func disableImmediately() {
        if verticalSetupRequested { stopVerticalSetup(keepRequested: false, message: "") }
        verticalGeometry.invalidate()
        if let previous = preferencesBeforeCalibration {
            engineStorage.withLock { $0.engine.restoreCalibrationPreferences(previous) }
        }
        preferencesBeforeCalibration = nil
        calibrationProgress = CalibrationProgress()
        recoveryTask?.cancel()
        recoveryTask = nil
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        stopScrollTap()
        engineStorage.withLock { bundle in
            bundle.calibrationGeneration &+= 1
            bundle.calibrationAccumulator = nil
            bundle.engine.invalidate(reason: .userDisabled)
        }
        syncPublishedState()
        preferencesStore.save(preferences)
    }

    public func setEnabled(_ enabled: Bool) {
        if !enabled {
            if preferences.verticalCompatibilityEnabled {
                var updated = preferences
                updated.isEnabled = false
                engineStorage.withLock { $0.engine.updatePreferences(updated) }
                syncPublishedState()
                preferencesStore.save(preferences)
                refreshPermissions()
            } else { disableImmediately() }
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
        let mode = updated.autoRebindCalibration?.attributionMode ?? activeCalibration?.attributionMode
        let verifiedDriverPID = mode == .hidppThumbWheelCorrelation ? Self.resolveUniqueVerifiedOptionsPlusAgentPID() : nil
        let livePermissions = PermissionService.currentSnapshot(
            inputMonitoringRequired: mode == .boundedHIDCorrelation || mode == .hidppThumbWheelCorrelation,
            inputMonitoringReady: hidMonitor?.isLiveHIDMonitoring == true
        )
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
            bundle.engine.updatePermissions(livePermissions)
            _ = bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: NativeZoomAdapter.currentOSVersionString,
                verifiedDriverPID: verifiedDriverPID
            )
        }
        syncPublishedState()

        if anyRouteReady {
            ensureScrollTapRunning(mode: .active)
        } else if !calibrationProgress.isCapturing {
            stopScrollTap()
        }
        preferencesStore.save(preferences)
        scheduleRecoveryIfNeeded()
    }

    /// Explicit independent observation-only setup, direct Bluetooth only.
    /// Existing horizontal intent is preserved and restored after observation.
    public func beginVerticalCompatibilitySetup() {
        guard !calibrationProgress.isCapturing, !verticalSetupCapturing,
              preferencesBeforeCalibration == nil else { return }
        verticalSetupRequested = true
        refreshPermissions(userInitiated: true)
        guard let device = verticalSetupCandidate,
              let pid = Self.resolveUniqueVerifiedOptionsPlusAgentPID(),
              permissions.accessibilityGranted, permissions.inputMonitoringGranted,
              permissions.inputMonitoringReady else {
            verticalSetupMessage = "Grant required access and connect one individual Logitech Bluetooth mouse with Options+."
            return
        }
        preferencesBeforeCalibration = preferences
        stopScrollTap()
        engineStorage.withLock { bundle in
            bundle.engine.invalidate(reason: .driverOrTopologyChanged)
            bundle.calibrationGeneration &+= 1
            bundle.verticalSetupAccumulator = VerticalSetupAccumulator(device: device, verifiedPID: pid)
        }
        verticalSetupPositive = 0
        verticalSetupNegative = 0
        verticalSetupCapturing = true
        verticalSetupMessage = "Roll only the main wheel twice in each direction. Nothing is remapped during this check."
        ensureScrollTapRunning(mode: .listenOnly)
        if !(scrollTap?.isRunning ?? false) {
            stopVerticalSetup(keepRequested: true, message: "Could not observe input. Recheck permissions.")
        }
        syncPublishedState()
    }

    public func cancelVerticalCompatibilitySetup() {
        stopVerticalSetup(keepRequested: false, message: "")
        refreshPermissions()
    }

    private func stopVerticalSetup(keepRequested: Bool, message: String) {
        if verticalSetupCapturing {
            stopScrollTap()
            let previous = preferencesBeforeCalibration
            preferencesBeforeCalibration = nil
            engineStorage.withLock { bundle in
                bundle.verticalSetupAccumulator = nil
                bundle.calibrationGeneration &+= 1
                if let previous { bundle.engine.restoreCalibrationPreferences(previous) }
            }
        }
        verticalSetupCapturing = false
        verticalSetupRequested = keepRequested
        verticalSetupPositive = 0
        verticalSetupNegative = 0
        verticalSetupMessage = message
        syncPublishedState()
    }

    /// The owner explicitly accepts the observed vertical route. This does
    /// not require or perform a horizontal calibration or native zoom pulse.
    public func finishVerticalCompatibilitySetup() {
        guard verticalSetupCapturing, let previous = preferencesBeforeCalibration else { return }
        let detected = Self.detectKnownDriverPresence()
        let live = verticalSetupCandidate
        let profile: VerticalCompatibilityProfile? = engineStorage.withLock { bundle in
            guard let acc = bundle.verticalSetupAccumulator,
                  detected.presence.scanComplete, detected.presence.openLogiCount == 0,
                  detected.optionsPlusPIDs == [acc.verifiedPID],
                  let live, live == acc.device,
                  bundle.engine.connectedDevices[live.registryEntryID] == acc.device,
                  bundle.engine.permissions.inputMonitoringGranted,
                  bundle.engine.permissions.inputMonitoringReady,
                  bundle.engine.permissions.accessibilityGranted else { return nil }
            return acc.profile(osVersionString: NativeZoomAdapter.currentOSVersionString)
        }
        guard let profile else {
            stopVerticalSetup(keepRequested: true, message: "Input identity changed or both directions are not verified. Retry.")
            refreshPermissions()
            return
        }
        stopVerticalSetup(keepRequested: false, message: "")
        var updated = previous
        updated.verticalCompatibilityProfile = profile
        updated.verticalCompatibilityEnabled = true
        engineStorage.withLock { $0.engine.restoreCalibrationPreferences(updated) }
        syncPublishedState()
        guard preferencesStore.save(preferences) else {
            engineStorage.withLock { $0.engine.restoreCalibrationPreferences(previous) }
            syncPublishedState()
            verticalSetupRequested = true
            verticalSetupMessage = "Could not save the verified profile. Retry."
            refreshPermissions()
            return
        }
        refreshPermissions(userInitiated: true)
    }

    public func startAttendedVerticalTrial(useWindowLocation: Bool) {
        guard !executableReplaced, preferences.verticalCompatibilityEnabled,
              verticalCompatibilityActive else { return }
        _ = verticalGeometry.startAttendedTrial(useWindowLocation: useWindowLocation)
        verticalCompatibilityGeometryStatus = verticalGeometry.statusText
    }

    public func stopAttendedVerticalTrial() {
        verticalGeometry.invalidate()
        verticalCompatibilityGeometryStatus = verticalGeometry.statusText
    }

    public func setVerticalCompatibilityEnabled(_ enabled: Bool) {
        verticalGeometry.invalidate()
        var updated = preferences
        updated.verticalCompatibilityEnabled = enabled
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
            bundle.lastObservedVerticalPID = nil
            if !enabled { bundle.engine.updateVerticalDriverPID(nil) }
        }
        syncPublishedState()
        preferencesStore.save(preferences)
        refreshPermissions(userInitiated: enabled)
        if !anyRouteReady && !calibrationProgress.isCapturing {
            stopScrollTap()
            syncPublishedState()
        }
    }

    public func setDirection(_ direction: ZoomDirection) {
        var updated = preferences
        updated.direction = direction
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
        }
        syncPublishedState()
        if preferencesBeforeCalibration == nil { preferencesStore.save(preferences) }
    }

    public func setSensitivity(_ sensitivity: Double) {
        var updated = preferences
        updated.sensitivity = DeltaNormalizer.clampSensitivity(sensitivity)
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
        }
        syncPublishedState()
        if preferencesBeforeCalibration == nil { preferencesStore.save(preferences) }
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
        stopScrollTap()
        engineStorage.withLock { bundle in
            bundle.engine.updatePreferences(updated)
            bundle.engine.invalidate(reason: .nativeRouteChanged)
        }
        calibrationProgress.nativeZoomTestSent = false
        calibrationProgress.nativeZoomUserConfirmed = false
        syncPublishedState()
        if preferencesBeforeCalibration == nil { preferencesStore.save(preferences) }
    }

    public func resetCalibration() {
        guard !verticalSetupRequested else { return }
        preferencesBeforeCalibration = nil
        recoveryTask?.cancel()
        recoveryTask = nil
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        stopScrollTap()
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
        guard !verticalSetupRequested else { return }
        if preferences.selectedDeviceKey == device.localSelectionKey { return }
        var updated = preferences
        updated.selectedDeviceKey = device.localSelectionKey
        updated.selectedDeviceDisplayName = device.displayName
        updated.isEnabled = false
        stopScrollTap()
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
        guard !verticalSetupRequested else { return }
        refreshPermissions()
        refreshConnectedDevicesIfNeeded()
        hidMonitor?.rediscoverHIDPPFeatures()
        guard permissions.accessibilityGranted else {
            calibrationProgress.statusMessage = "Grant Accessibility permission first."
            return
        }

        // Resolve the latest live DeviceFingerprint so reconnected devices (which get
        // fresh IORegistry entry & sender IDs) are never calibrated with stale IDs.
        let exact = connectedDevices.filter { $0.registryEntryID == device.registryEntryID && !$0.isBuiltInOrTrackpad }
        let matching = connectedDevices.filter { $0.localSelectionKey == device.localSelectionKey && !$0.isBuiltInOrTrackpad }
        guard let liveDevice = exact.count == 1 ? exact.first : (matching.count == 1 ? matching.first : nil) else {
            calibrationProgress.statusMessage = "Mouse is not uniquely connected. Reconnect it and try again."
            return
        }
        if preferencesBeforeCalibration == nil {
            preferencesBeforeCalibration = preferences
        }
        recoveryTask?.cancel()
        recoveryTask = nil
        // Disable active interception during calibration so normal input is never disrupted.
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        stopScrollTap()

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
            bundle.calibrationGeneration &+= 1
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
            stopScrollTap()
        }
        calibrationProgress.isCapturing = false
        if calibrationProgress.attributionReady {
            calibrationProgress.statusMessage = "Wheel detected. Confirm that native screen zoom works."
        } else {
            calibrationProgress.statusMessage = "Wheel not yet verified. Try again."
        }
        syncPublishedState()
    }

    public func cancelCalibration() {
        guard preferencesBeforeCalibration != nil || calibrationProgress.isCapturing else { return }
        let previous = preferencesBeforeCalibration
        preferencesBeforeCalibration = nil
        stopScrollTap()
        engineStorage.withLock { bundle in
            bundle.calibrationGeneration &+= 1
            bundle.calibrationAccumulator = nil
            bundle.recentHIDPPSamples.removeAll(keepingCapacity: true)
            if let previous {
                bundle.engine.restoreCalibrationPreferences(previous)
            }
        }
        if let previous {
            zoomAdapter = NativeZoomAdapter(postLocation: NativeZoomPostLocation(destination: previous.postDestination))
        }
        calibrationProgress = CalibrationProgress()
        calibrationProgress.statusMessage = "Calibration cancelled."
        syncPublishedState()
        if previous != nil { refreshPermissions() }
        scheduleRecoveryIfNeeded()
    }

    /// Sends a single bounded, modest native Zoom pulse (+2 pixels) during attended
    /// calibration so the user can visually confirm real macOS screen magnification.
    public func runAttendedZoomPulseTest(direction: Int32 = 2) {
        guard calibrationProgress.attributionReady, preferencesBeforeCalibration != nil else { return }
        guard direction > 0 || calibrationProgress.nativeZoomTestSent else { return }
        guard spiSelfCheckPassed else {
            calibrationProgress.statusMessage = "Native zoom SPI self-check failed; route unavailable."
            return
        }
        let safeDirection = max(-20, min(20, direction))
        let delta = NormalizedZoomDelta(
            isContinuous: true,
            primaryDelta: safeDirection,
            fixedPtDelta: Double(safeDirection)
        )
        let outcome = zoomAdapter.emit(delta: delta)
        if outcome.succeeded {
            calibrationProgress.nativeZoomTestSent = true
            calibrationProgress.statusMessage = direction > 0 ? "Did your Mac screen magnify?" : "Restore pulse sent. Confirm if the zoom worked."
        } else {
            calibrationProgress.nativeZoomTestSent = false
            calibrationProgress.statusMessage = outcome.reason ?? "Native zoom pulse failed."
        }
    }

    /// Finalizes calibration ONLY after attribution matched AND user explicitly confirmed
    /// real visible native macOS screen magnification.
    @discardableResult
    public func confirmCalibrationAndEnable(enableImmediately: Bool = true) -> Bool {
        guard preferencesBeforeCalibration != nil,
              calibrationProgress.attributionReady,
              calibrationProgress.nativeZoomTestSent,
              permissions.accessibilityGranted else { return false }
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

        let needsRaw = cal.attributionMode != .directSenderID
        let livePermissions = PermissionService.currentSnapshot(inputMonitoringRequired: needsRaw,
            inputMonitoringReady: hidMonitor?.isLiveHIDMonitoring == true)
        guard livePermissions.isReadyForActiveTap else {
            calibrationProgress.statusMessage = "Required permissions or live mouse monitoring changed. Recheck access and retry."
            refreshPermissions()
            return false
        }
        stopScrollTap()

        engineStorage.withLock { bundle in
            bundle.calibrationGeneration &+= 1
            bundle.calibrationAccumulator = nil
            bundle.engine.updatePermissions(livePermissions)
            bundle.engine.applyCalibration(cal)
            if enableImmediately {
                var prefs = bundle.engine.preferences
                prefs.isEnabled = true
                bundle.engine.updatePreferences(prefs)
            }
        }

        guard engineStorage.withLock({ $0.engine.calibration != nil }) else {
            calibrationProgress.statusMessage = "Mouse disconnected. Reconnect it and try again."
            calibrationProgress.attributionReady = false
            return false
        }
        syncPublishedState()
        guard preferencesStore.save(preferences) else {
            if let previous = preferencesBeforeCalibration {
                engineStorage.withLock { $0.engine.restoreCalibrationPreferences(previous) }
                zoomAdapter = NativeZoomAdapter(postLocation: NativeZoomPostLocation(destination: previous.postDestination))
            }
            preferencesBeforeCalibration = nil
            calibrationProgress = CalibrationProgress()
            calibrationProgress.statusMessage = "Could not save calibration. Check disk access, then retry setup."
            syncPublishedState()
            return false
        }
        preferencesBeforeCalibration = nil
        calibrationProgress.isCapturing = false
        calibrationProgress.nativeZoomUserConfirmed = true
        calibrationProgress.statusMessage = "Calibration saved. Your mouse is ready."

        // Re-check permissions immediately so Input Monitoring is enforced for correlated modes.
        refreshPermissions()
        if anyRouteReady {
            ensureScrollTapRunning(mode: .active)
        }
        return true
    }

    /// Read-only checks run on lifecycle/timer; only explicit UI actions request
    /// permissions or retry a previously failed granted-but-unavailable monitor.
    public func refreshPermissions(userInitiated: Bool = false) {
        guard !isTerminating, checkRunningExecutable() else { return }
        let before = permissions
        let detected = Self.detectKnownDriverPresence()
        if driverPresence != detected.presence { driverPresence = detected.presence }
        if routingDiagnosticsActive {
            let current = detected.presence.scanComplete && detected.presence.openLogiCount == 0
                && detected.optionsPlusPIDs.count == 1 ? detected.optionsPlusPIDs.first : nil
            if current != annotatedDiagnosticDriverPID || !detected.presence.scanComplete {
                annotatedEvidence?.withLock { $0.interrupt() }
                endRoutingDiagnostics()
            }
        }
        if preferencesBeforeCalibration == nil,
           preferences.verticalCompatibilityProfile != nil
            || preferences.autoRebindCalibration?.attributionMode == .hidppThumbWheelCorrelation
            || preferences.verifiedProfiles.contains(where: { $0.attributionMode == .hidppThumbWheelCorrelation }) {
            let context: VerifiedDriverContext
            if !detected.presence.scanComplete
                || detected.presence.openLogiCount > 1
                || (detected.presence.openLogiCount > 0 && !detected.optionsPlusPIDs.isEmpty) {
                context = .ambiguous
            } else if detected.presence.openLogiCount == 1 {
                context = .openLogiCandidate
            } else {
                context = VerifiedDriverContext(verifiedPIDs: detected.optionsPlusPIDs)
            }
            engineStorage.withLock { bundle in
                bundle.engine.reconcileVerifiedDriverContext(context)
                if bundle.lastObservedVerticalPID != detected.optionsPlusPIDs.first
                    || detected.optionsPlusPIDs.count != 1 || detected.presence.openLogiCount > 0 {
                    bundle.lastObservedVerticalPID = nil
                }
            }
            syncPublishedState()
        }
        let verticalNeedsRaw = verticalSetupRequested || (preferences.verticalCompatibilityEnabled && !preferences.isEnabled)
        let requiresIM: Bool = engineStorage.withLock { bundle in
            if verticalNeedsRaw { return true }
            let activeMode = bundle.engine.calibration?.attributionMode
            let savedMode = (bundle.engine.preferences.isEnabled || bundle.engine.preferences.verticalCompatibilityEnabled)
                ? bundle.engine.preferences.autoRebindCalibration?.attributionMode : nil
            let effectiveMode = activeMode ?? savedMode
            return effectiveMode == .boundedHIDCorrelation || effectiveMode == .hidppThumbWheelCorrelation
        }
        func snapshot() -> PermissionSnapshot {
            PermissionService.currentSnapshot(inputMonitoringRequired: requiresIM,
                inputMonitoringReady: hidMonitor?.isLiveHIDMonitoring == true)
        }
        var perms = snapshot()
        // Retire any partly captured evidence on loss; optional Input Monitoring
        // can still be declined before starting a direct-sender calibration.
        let capturePermissionLost = !perms.accessibilityGranted
            || (before.inputMonitoringGranted && !perms.inputMonitoringGranted)
        let setupPID = engineStorage.withLock { $0.verticalSetupAccumulator?.verifiedPID }
        if verticalSetupCapturing && (!perms.accessibilityGranted || !perms.inputMonitoringGranted
            || !perms.inputMonitoringReady || detected.optionsPlusPIDs.count != 1
            || detected.optionsPlusPIDs.first != setupPID || detected.presence.openLogiCount != 0) {
            stopVerticalSetup(keepRequested: true, message: "Mouse access or driver changed. Recheck before trying again.")
        }
        if capturePermissionLost && (calibrationProgress.isCapturing || calibrationProgress.attributionReady) {
            stopScrollTap()
            engineStorage.withLock { bundle in
                bundle.calibrationGeneration &+= 1
                bundle.calibrationAccumulator = nil
                bundle.recentHIDPPSamples.removeAll(keepingCapacity: true)
            }
            calibrationProgress.isCapturing = false
            calibrationProgress.attributionReady = false
            calibrationProgress.nativeZoomTestSent = false
            calibrationProgress.statusMessage = "Mouse permissions changed. Allow required access, then retry the wheel check."
        }
        let suspended = engineStorage.withLock { bundle -> Bool in
            if bundle.engine.permissions != perms {
                bundle.lastObservedCalibration = nil
                bundle.lastObservedVerticalPID = nil
            }
            bundle.engine.updatePermissions(perms)
            return bundle.engine.isSuspended
        }
        if !perms.isReadyForActiveTap && !calibrationProgress.isCapturing {
            stopScrollTap()
        }
        if let monitor = hidMonitor, !suspended || !perms.inputMonitoringGranted {
            let topologyChanged = !monitor.isLiveHIDMonitoring && perms.inputMonitoringGranted
                && HIDDeviceMonitor.enumerateConnectedPointingDevicesReadOnly() != connectedDevices
            let action = inputMonitorRecovery.next(granted: perms.inputMonitoringGranted,
                live: monitor.isLiveHIDMonitoring, explicitRetry: userInitiated || topologyChanged)
            switch action {
            case .stop:
                monitor.stop()
                perms = snapshot()
                engineStorage.withLock { $0.engine.updatePermissions(perms) }
            case .start:
                monitor.stop()
                _ = monitor.start()
                perms = snapshot()
                engineStorage.withLock { $0.engine.updatePermissions(perms) }
                if perms.inputMonitoringReady { handleDevicesChanged(monitor.currentDevices()) }
            case .none: break
            }
        }
        if suspended {
            if verticalSetupCapturing { stopVerticalSetup(keepRequested: false, message: "") }
            stopScrollTap()
            syncPublishedState()
            return
        }
        let compatibilityPID = (preferences.verticalCompatibilityProfile != nil || preferences.autoRebindCalibration?.attributionMode == .hidppThumbWheelCorrelation) && perms.isReadyForActiveTap
            ? Self.resolveUniqueVerifiedOptionsPlusAgentPID() : nil
        engineStorage.withLock { $0.engine.updateVerticalDriverPID(compatibilityPID, currentOSVersion: NativeZoomAdapter.currentOSVersionString) }
        if !before.isReadyForActiveTap && perms.isReadyForActiveTap {
            hidMonitor?.rediscoverHIDPPFeatures()
            refreshLiveDeviceSnapshotAndRecover()
        } else {
            refreshConnectedDevicesIfNeeded()
        }
        if !perms.isReadyForActiveTap && !calibrationProgress.isCapturing {
            stopScrollTap()
        } else if perms.isReadyForActiveTap && !calibrationProgress.isCapturing
                  && !verticalSetupCapturing && preferencesBeforeCalibration == nil {
            let healthy = anyRouteReady && (scrollTap?.isRunning ?? false)
            if !healthy { attemptSafeRecoveryIfEligible() }
            if !anyRouteReady && scrollTap?.isRunning == true {
                stopScrollTap()
            }
        }
        syncPublishedState()
    }

    // MARK: - Internal event & health coordination

    /// Explicit attended capture, limited to the currently running tap. A replacement
    /// generation never inherits the request or its report automatically.
    public func repairAccessibility() {
        _ = PermissionService.requestAccessibilityPermissionPrompt()
        PermissionService.openAccessibilitySettings()
        refreshPermissions(userInitiated: true)
    }

    public func repairInputMonitoring() {
        _ = PermissionService.requestInputMonitoringPermissionPrompt()
        PermissionService.openInputMonitoringSettings()
        refreshPermissions(userInitiated: true)
    }

    public func beginRoutingDiagnostics() {
        guard !routingDiagnosticsActive, let tap = scrollTap, tap.isRunning,
              tap.mode == .active else { return }
        // The secondary observer is read-only, explicitly attended, and bounded
        // even if main-actor stop is delayed. Failure never blocks active zoom.
        let deadline = DispatchTime.now().uptimeNanoseconds &+ 45_000_000_000
        let evidence = LockedBox(AnnotatedScrollEvidence())
        let driver = Self.resolveUniqueVerifiedOptionsPlusAgentPID()
        annotatedDiagnosticDriverPID = driver
        evidence.withLock { $0.start() }
        let observer = ScrollEventTap(mode: .listenOnly, zoomAdapter: zoomAdapter,
            classifyHandler: { _ in .passThrough(.inactiveState) },
            annotatedDiagnosticObserver: { event in
                evidence.withLock {
                    guard DispatchTime.now().uptimeNanoseconds < deadline else {
                        $0.stop()
                        return
                    }
                    AnnotatedScrollProbe.observe(event, verifiedDriverPID: driver, evidence: &$0)
                }
            },
            tapDisabledHandler: { _ in
                evidence.withLock { $0.interrupt() }
                return false
            }, emitFailureHandler: { _ in })
        if observer.start(timeoutSeconds: 1) {
            annotatedDiagnosticTap = observer
        } else {
            evidence.set(.init())
        }
        annotatedEvidence = evidence
        tap.beginRoutingDiagnostics(deadlineNs: deadline)
        engineStorage.withLock {
            $0.routingInputEvidence = ScrollRoutingDiagnostics()
            $0.routingEvidenceDeadlineNs = deadline
        }
        routingDiagnosticsReport = nil
        routingDiagnosticsActive = true
        routingDiagnosticTimeout = Task { @MainActor [weak self] in
            let now = DispatchTime.now().uptimeNanoseconds
            try? await Task.sleep(nanoseconds: deadline > now ? deadline - now : 0)
            guard !Task.isCancelled else { return }
            self?.endRoutingDiagnostics()
        }
    }

    public func endRoutingDiagnostics() {
        routingDiagnosticTimeout?.cancel()
        routingDiagnosticTimeout = nil
        // Freeze both reports before waiting for secondary tap teardown.
        var report = scrollTap?.endRoutingDiagnostics()
        let input = engineStorage.withLock { bundle -> ScrollRoutingDiagnostics? in
            defer { bundle.routingInputEvidence = nil; bundle.routingEvidenceDeadlineNs = 0 }
            return bundle.routingInputEvidence
        }
        annotatedEvidence?.withLock { $0.stop() }
        annotatedDiagnosticTap?.stop()
        annotatedDiagnosticTap = nil
        report?.annotatedScroll = annotatedEvidence?.get() ?? .init()
        annotatedEvidence = nil
        annotatedDiagnosticDriverPID = nil
        report?.selectedHIDHorizontal = input?.selectedHIDHorizontal ?? 0
        report?.selectedHIDVertical = input?.selectedHIDVertical ?? 0
        report?.selectedHIDPPReports = input?.selectedHIDPPReports ?? 0
        report?.selectedHIDPPRotations = input?.selectedHIDPPRotations ?? 0
        routingDiagnosticsReport = report
        routingDiagnosticsActive = false
    }

    private func stopScrollTap() {
        // Stop the active filter first; diagnostic teardown must not delay fail-open.
        scrollTap?.stop()
        if routingDiagnosticsActive { endRoutingDiagnostics() }
        scrollTap = nil
    }

    private func ensureScrollTapRunning(mode: ScrollEventTap.Mode) {
        guard !isTerminating, checkRunningExecutable() else { return }
        if let existing = scrollTap, existing.isRunning, existing.mode == mode {
            return
        }
        stopScrollTap()
        let storage = engineStorage
        let geometry = verticalGeometry
        let binaryGuard = executableGuard
        geometry.invalidate()
        storage.withLock { bundle in
            bundle.lastObservedCalibration = nil
            bundle.lastObservedVerticalPID = nil
        }
        let tap = ScrollEventTap(
            mode: mode,
            zoomAdapter: zoomAdapter,
            diagnosticDriverPID: activeCalibration?.verifiedDriverPID ?? Self.resolveUniqueVerifiedOptionsPlusAgentPID(),
            verticalCompatibilityHandler: { snapshot, point in
                guard let sample = storage.withLock({ bundle -> RawHIDWheelSample? in
                    guard let sample = bundle.engine.claimVerticalCompatibilitySample(snapshot) else { return nil }
                    bundle.lastObservedVerticalPID = snapshot.sourceProcessID
                    return sample
                }) else { return .notAttributed }
                guard let target = geometry.target(sample: sample, event: point,
                    now: DispatchTime.now().uptimeNanoseconds)
                else { return .geometryUnavailable }
                let authorized: @Sendable () -> Bool = { geometry.authorizes(target.authorization) }
                return target.witness.map { .correctedWindowTarget(target.target, $0, authorized) }
                    ?? .correctedTarget(target.target, authorized)
            },
            classifyHandler: { [weak self] snapshot in
                let (decision, shouldCheck): (ClassificationDecision, Bool) = storage.withLock { bundle in
                    let decision = bundle.engine.classify(snapshot)
                    switch decision {
                    case .emitNativeZoom, .absorbSubUnitCarry:
                        bundle.lastObservedCalibration = bundle.engine.calibration
                    case .passThrough: break
                    }
                    if snapshot.hasNonZeroHorizontalAxis && !snapshot.hasNonZeroVerticalOrTertiaryAxis,
                       snapshot.userData != WheelSeeEventConstants.originMarker {
                        if case .passThrough(let reason) = decision {
                            bundle.lastHorizontalPassThroughReason = reason
                        } else {
                            bundle.lastHorizontalPassThroughReason = nil
                        }
                    }
                    let mismatch = decision == .passThrough(.hidCorrelationSourceProcessMismatch)
                    let due = snapshot.timestampNs >= bundle.lastRecoverySignalNs
                        && snapshot.timestampNs - bundle.lastRecoverySignalNs >= 500_000_000
                    if mismatch && due { bundle.lastRecoverySignalNs = snapshot.timestampNs }
                    return (decision, mismatch && due)
                }
                if shouldCheck {
                    Task { @MainActor [weak self] in
                        self?.revalidateDriverAndRecover()
                    }
                }
                return decision
            },
            diagnosticObserver: { [weak self] snapshot in
                let verticalCounts = storage.withLock { bundle -> (Int, Int, UInt64)? in
                    guard var acc = bundle.verticalSetupAccumulator else { return nil }
                    acc.observe(snapshot, raw: bundle.engine.hidBuffer.snapshotChronological())
                    bundle.verticalSetupAccumulator = acc
                    return (acc.positive, acc.negative, bundle.calibrationGeneration)
                }
                if let verticalCounts {
                    Task { @MainActor [weak self] in
                        guard let self, self.verticalSetupCapturing,
                              storage.withLock({ $0.calibrationGeneration == verticalCounts.2 }) else { return }
                        self.verticalSetupPositive = verticalCounts.0
                        self.verticalSetupNegative = verticalCounts.1
                    }
                }
                let updatedCounts: (direct: Int, hid: Int, ambiguous: Int, ready: Bool, generation: UInt64)? = storage.withLock { bundle in
                    guard var acc = bundle.calibrationAccumulator else { return nil }
                    let recentHID = bundle.engine.hidBuffer.snapshotChronological()
                    let recentHIDPP = bundle.recentHIDPPSamples
                    acc.observe(scroll: snapshot, recentHIDSamples: recentHID, recentHIDPPSamples: recentHIDPP)
                    bundle.calibrationAccumulator = acc
                    return (
                        acc.directSenderMatches,
                        acc.hidCorrelatedMatches + acc.hidppThumbWheelMatches,
                        acc.ambiguousEvents,
                        acc.buildProposedCalibration(nativeZoomVerified: false, nowUptimeNs: snapshot.timestampNs) != nil,
                        bundle.calibrationGeneration
                    )
                }
                if let updatedCounts {
                    Task { @MainActor [weak self] in
                        guard let self, self.calibrationProgress.isCapturing,
                              storage.withLock({ $0.calibrationGeneration == updatedCounts.generation }) else { return }
                        self.calibrationProgress.attributionReady = updatedCounts.ready
                        self.calibrationProgress.directSenderMatches = updatedCounts.direct
                        self.calibrationProgress.hidCorrelatedMatches = updatedCounts.hid
                        self.calibrationProgress.ambiguousEvents = updatedCounts.ambiguous
                        if updatedCounts.direct >= 2 {
                            self.calibrationProgress.statusMessage = "Direct sender identity confirmed (\(updatedCounts.direct) events). Test native zoom next."
                        } else if updatedCounts.ready {
                            self.calibrationProgress.statusMessage = "Bounded HID correlation confirmed (\(updatedCounts.hid) events). Test native zoom next."
                        }
                    }
                }
            },
            tapDisabledHandler: { timestampNs in
                // Exceptional disable/recovery only, never the normal input callback.
                if binaryGuard?.isCurrent() == false { return false }
                return storage.withLock { bundle in
                    bundle.engine.handleTapDisabled(at: timestampNs)
                }
            },
            tapRecoveryStoppedHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.checkRunningExecutable() else { return }
                    guard self.scrollTap?.isRunning != true else { return }
                    if self.routingDiagnosticsActive { self.endRoutingDiagnostics() }
                    self.scrollTap = nil
                    self.syncPublishedState()
                }
            },
            emitFailureHandler: { [weak self] _ in
                storage.withLock { bundle in
                    bundle.engine.invalidate(reason: .nativeRouteFailed)
                }
                Task { @MainActor [weak self] in
                    if self?.routingDiagnosticsActive == true { self?.endRoutingDiagnostics() }
                    self?.stopScrollTap()
                    self?.syncPublishedState()
                }
            }
        )
        if tap.start() {
            self.scrollTap = tap
            syncPublishedState()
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
        guard !isTerminating else { return }
        guard !executableReplaced else { return }
        if verticalSetupCapturing {
            let setupDevice = engineStorage.withLock { $0.verticalSetupAccumulator?.device }
            if devices.filter({ VerticalCompatibilityProfile.isEligible($0) }).count != 1
                || !devices.contains(where: { $0 == setupDevice }) {
                stopVerticalSetup(keepRequested: true, message: "Mouse changed during setup. Retry.")
            }
        }
        verticalGeometry.invalidate()
        engineStorage.withLock { bundle in
            bundle.lastObservedCalibration = nil
            bundle.lastObservedVerticalPID = nil
        }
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
            bundle.engine.updateVerticalDriverPID(verifiedDriverPID, currentOSVersion: currentOS)
            return bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: currentOS,
                verifiedDriverPID: verifiedDriverPID
            )
        }
        connectedDevices = devices
        if let target = calibrationProgress.targetDevice,
           (calibrationProgress.isCapturing || calibrationProgress.attributionReady),
           !devices.contains(where: { $0.registryEntryID == target.registryEntryID && $0.senderRegistryIDs == target.senderRegistryIDs }) {
            stopScrollTap()
            engineStorage.withLock { bundle in
                bundle.calibrationGeneration &+= 1
                bundle.calibrationAccumulator = nil
            }
            calibrationProgress.isCapturing = false
            calibrationProgress.attributionReady = false
            calibrationProgress.nativeZoomTestSent = false
            calibrationProgress.statusMessage = "Mouse disconnected. Reconnect it and retry the wheel check."
        }
        syncPublishedState()
        if anyRouteReady && preferencesBeforeCalibration == nil && (rebound || scrollTap == nil || !(scrollTap?.isRunning ?? false)) {
            ensureScrollTapRunning(mode: .active)
            preferencesStore.save(preferences)
        } else if !anyRouteReady && !calibrationProgress.isCapturing && !verticalSetupCapturing {
            stopScrollTap()
        }
        scheduleRecoveryIfNeeded()
    }

    private func handleInvalidation(_ reason: InvalidationReason) {
        guard !isTerminating else { return }
        if verticalSetupCapturing { stopVerticalSetup(keepRequested: false, message: "") }
        verticalGeometry.invalidate()
        recoveryTask?.cancel()
        recoveryTask = nil
        wakeRecoveryTask?.cancel()
        wakeRecoveryTask = nil
        stopScrollTap()
        let stillSuspended: Bool = engineStorage.withLock { bundle in
            bundle.calibrationGeneration &+= 1
            bundle.calibrationAccumulator = nil
            bundle.recentHIDPPSamples.removeAll(keepingCapacity: true)
            bundle.lastObservedCalibration = nil
            bundle.lastObservedVerticalPID = nil
            bundle.engine.invalidate(reason: reason)
            return bundle.engine.isSuspended
        }
        if calibrationProgress.isCapturing || calibrationProgress.attributionReady {
            calibrationProgress.isCapturing = false
            calibrationProgress.attributionReady = false
            calibrationProgress.nativeZoomTestSent = false
            calibrationProgress.statusMessage = "Mouse or session changed. Retry the wheel check."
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
        scheduleRecoveryIfNeeded()
    }

    private func scheduleRecoveryIfNeeded() {
        guard !isTerminating, recoveryTask == nil, (preferences.isEnabled || preferences.verticalCompatibilityEnabled), (preferences.autoRebindCalibration != nil || preferences.verticalCompatibilityProfile != nil),
              !anyRouteReady, preferencesBeforeCalibration == nil,
              !engineStorage.withLock({ $0.engine.isSuspended }) else { return }
        recoveryTask = Task { @MainActor [weak self] in
            for delay in [UInt64(150_000_000), 350_000_000, 750_000_000, 1_500_000_000] {
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
                guard let self, !Task.isCancelled, (self.preferences.isEnabled || self.preferences.verticalCompatibilityEnabled),
                      !self.anyRouteReady, self.preferencesBeforeCalibration == nil,
                      !self.engineStorage.withLock({ $0.engine.isSuspended }) else { break }
                self.refreshPermissions()
            }
            guard !Task.isCancelled else { return }
            self?.recoveryTask = nil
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
        guard !isTerminating, !executableReplaced, preferencesBeforeCalibration == nil else { return }
        let currentOS = NativeZoomAdapter.currentOSVersionString
        let mode = preferences.autoRebindCalibration?.attributionMode
        let verifiedDriverPID = (mode == .hidppThumbWheelCorrelation || preferences.verticalCompatibilityProfile != nil)
            ? Self.resolveUniqueVerifiedOptionsPlusAgentPID() : nil
        let (suspended, rebound): (Bool, Bool) = engineStorage.withLock { bundle in
            guard !bundle.engine.isSuspended else {
                return (true, false)
            }
            bundle.engine.updateVerticalDriverPID(verifiedDriverPID, currentOSVersion: currentOS)
            let didRebind = bundle.engine.tryAutoRebind(
                nowUptimeNs: DispatchTime.now().uptimeNanoseconds,
                currentOSVersion: currentOS,
                verifiedDriverPID: verifiedDriverPID
            )
            return (false, didRebind)
        }
        syncPublishedState()
        if suspended {
            stopScrollTap()
            return
        }
        if anyRouteReady && (rebound || scrollTap == nil || !(scrollTap?.isRunning ?? false)) {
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

    private func revalidateDriverAndRecover() {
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
    }

    @discardableResult
    private func checkRunningExecutable() -> Bool {
        guard !executableReplaced else { return false }
        guard executableGuard?.isCurrent() != false else {
            executableReplaced = true
            if routingDiagnosticsActive { endRoutingDiagnostics() }
            if verticalSetupRequested { stopVerticalSetup(keepRequested: false, message: "") }
            verticalGeometry.invalidate()
            stopScrollTap()
            hidMonitor?.stop()
            hidMonitor = nil
            recoveryTask?.cancel()
            recoveryTask = nil
            wakeRecoveryTask?.cancel()
            wakeRecoveryTask = nil
            executableWatcher?.cancel()
            executableWatcher = nil
            engineStorage.withLock { bundle in
                bundle.engine.invalidate(reason: .driverOrTopologyChanged)
                bundle.calibrationAccumulator = nil
                bundle.calibrationGeneration &+= 1
            }
            syncPublishedState()
            return false
        }
        return true
    }

    private func pollHealthAndPermissions() {
        guard !isTerminating, checkRunningExecutable() else { return }
        let before = preferences.autoRebindCalibration
        revalidateDriverAndRecover()
        if let tap = scrollTap, tap.recordedEventCount != latencySummary.totalRecorded {
            let nextSummary = tap.latencySummary()
            if nextSummary != latencySummary {
                latencySummary = nextSummary
            }
        }
        syncPublishedState()
        if preferencesBeforeCalibration == nil && before != preferences.autoRebindCalibration {
            preferencesStore.save(preferences)
        }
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
        detectKnownDriverPresence().optionsPlusPIDs
    }

    /// Identity only, not attribution: public OpenLogi packaging metadata
    /// (718a55ee2ae58e29390be9b948620922463bbc3d) names this exact agent.
    nonisolated internal static func isOpenLogiCandidatePath(_ path: String) -> Bool {
        path.hasSuffix("/OpenLogi.app/Contents/Library/LoginItems/OpenLogiAgent.app/Contents/MacOS/openlogi-agent")
    }

    nonisolated private static func detectKnownDriverPresence()
        -> (presence: MouseDriverPresence, optionsPlusPIDs: Set<Int32>) {
        enumerateKnownDrivers(
            listPIDs: { buffer, bufferBytes in proc_listallpids(buffer, bufferBytes) },
            pathForPID: { pid in
                var pathBuf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
                let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
                guard len > 0 else { return nil }
                return String(cString: pathBuf)
            })
    }

    nonisolated internal static func enumerateVerifiedOptionsPlusAgentPIDs(
        listPIDs: (_ buffer: UnsafeMutablePointer<pid_t>?, _ bufferBytes: Int32) -> Int32,
        pathForPID: (_ pid: pid_t) -> String?
    ) -> Set<Int32> {
        enumerateKnownDrivers(listPIDs: listPIDs, pathForPID: pathForPID).optionsPlusPIDs
    }

    nonisolated internal static func enumerateKnownDrivers(
        listPIDs: (_ buffer: UnsafeMutablePointer<pid_t>?, _ bufferBytes: Int32) -> Int32,
        pathForPID: (_ pid: pid_t) -> String?
    ) -> (presence: MouseDriverPresence, optionsPlusPIDs: Set<Int32>) {
        let initialCount = listPIDs(nil, 0)
        guard initialCount > 0 else { return (.init(), []) }
        var capacity = max(64, Int(initialCount) + 64)
        var pids: [pid_t] = []
        var actualCount = 0
        var complete = false
        for _ in 0..<3 {
            pids = [pid_t](repeating: 0, count: capacity)
            let byteSize = Int32(clamping: capacity * MemoryLayout<pid_t>.size)
            let count = listPIDs(&pids, byteSize)
            guard count > 0 else { return (.init(), []) }
            actualCount = min(Int(count), capacity)
            if Int(count) < capacity { complete = true; break }
            capacity *= 2
        }
        // Never present a truncated process list as proof a driver is absent.
        guard complete else { return (.init(), []) }
        var options: Set<Int32> = []
        var openLogi: Set<Int32> = []
        for pid in pids.prefix(actualCount) {
            guard pid > 0, let path = pathForPID(pid) else { continue }
            if isVerifiedOptionsPlusAgentPath(path) { options.insert(pid) }
            else if isOpenLogiCandidatePath(path) { openLogi.insert(pid) }
        }
        return (.init(scanComplete: true, optionsPlusCount: options.count, openLogiCount: openLogi.count), options)
    }

    private func syncPublishedState() {
        if routingDiagnosticsActive && !(scrollTap?.isRunning ?? false) {
            // Preserve the stopped generation's aggregate receipt while the
            // tap is still owned; no new listeners, no raw input retained.
            endRoutingDiagnostics()
        }
        let snap = engineStorage.withLock { bundle in
            (
                bundle.engine.operationalState,
                bundle.engine.permissions,
                bundle.engine.preferences,
                bundle.engine.calibration,
                bundle.engine.counters,
                bundle.lastHorizontalPassThroughReason,
                bundle.engine.isVerticalCompatibilityReady,
                bundle.engine.isVerticalCompatibilityAvailable,
                bundle.lastObservedCalibration == bundle.engine.calibration && bundle.engine.calibration != nil
                    ? bundle.engine.calibration?.attributionMode : nil,
                bundle.lastObservedVerticalPID != nil
            )
        }
        if operationalState != snap.0 { operationalState = snap.0 }
        if permissions != snap.1 { permissions = snap.1 }
        if preferences != snap.2 { preferences = snap.2 }
        if activeCalibration != snap.3 { activeCalibration = snap.3 }
        if counters != snap.4 { counters = snap.4 }
        if lastHorizontalPassThroughReason != snap.5 { lastHorizontalPassThroughReason = snap.5 }
        let compatibilityActive = snap.6 && (scrollTap?.isRunning ?? false) && scrollTap?.mode == .active
        if verticalCompatibilityActive != compatibilityActive { verticalCompatibilityActive = compatibilityActive }
        let geometryStatus = compatibilityActive ? verticalGeometry.statusText
            : "Inactive: verified mouse, driver, permissions or active tap unavailable."
        if verticalCompatibilityGeometryStatus != geometryStatus { verticalCompatibilityGeometryStatus = geometryStatus }
        if verticalCompatibilityAvailable != snap.7 { verticalCompatibilityAvailable = snap.7 }
        let observed = compatibilityActive && snap.9 ? AttributionMode.hidppThumbWheelCorrelation : snap.8
        let status = MouseProfileStatus(driver: driverPresence, liveMode: snap.3?.attributionMode,
            observedMode: observed, savedMode: snap.2.autoRebindCalibration?.attributionMode,
            horizontalEnabled: snap.2.isEnabled, horizontalActive: snap.0.isActive && (scrollTap?.isRunning ?? false),
            verticalAvailable: snap.7, verticalEnabled: snap.2.verticalCompatibilityEnabled,
            verticalArmed: compatibilityActive, permissionsReady: snap.1.isReadyForActiveTap)
        if mouseProfileStatus != status { mouseProfileStatus = status }
    }
}
