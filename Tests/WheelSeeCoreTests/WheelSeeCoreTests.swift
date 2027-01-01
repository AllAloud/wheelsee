import XCTest
import CoreGraphics
@testable import WheelSeeCore

/// Deterministic PRNG (SplitMix64) so synthetic classification matrices are 100% reproducible.
private struct DeterministicRNG {
    private var state: UInt64

    init(seed: UInt64) {
        self.state = seed
    }

    mutating func nextUInt64() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextInt(in range: ClosedRange<Int>) -> Int {
        let span = UInt64(range.upperBound - range.lowerBound + 1)
        return range.lowerBound + Int(nextUInt64() % span)
    }
}

final class WheelSeeCoreTests: XCTestCase {
    private let mx4Bluetooth = DeviceFingerprint(
        registryEntryID: 0x1000_0042,
        vendorID: 0x046D,
        productID: 0xB034,
        locationID: 0x0001_0001,
        productName: "MX Master 4",
        manufacturer: "Logitech",
        transportRaw: "Bluetooth Low Energy",
        supportsHorizontalWheel: true,
        isBuiltInOrTrackpad: false
    )

    private let otherMouse = DeviceFingerprint(
        registryEntryID: 0x1000_0099,
        vendorID: 0x046D,
        productID: 0xC08B,
        locationID: 0x0002_0001,
        productName: "Other Mouse",
        manufacturer: "Logitech",
        transportRaw: "USB",
        supportsHorizontalWheel: true,
        isBuiltInOrTrackpad: false
    )

    private let builtInTrackpad = DeviceFingerprint(
        registryEntryID: 0x1000_0001,
        vendorID: 0x05AC,
        productID: 0x0340,
        locationID: 0x0000_0001,
        productName: "Apple Internal Trackpad",
        manufacturer: "Apple Inc.",
        transportRaw: "SPI",
        supportsHorizontalWheel: true,
        isBuiltInOrTrackpad: true
    )

    private func makeActiveEngine(
        mode: AttributionMode = .directSenderID,
        hidToEventSign: Int = 1,
        direction: ZoomDirection = .normal,
        sensitivity: Double = 1.0
    ) -> ZoomClassifierEngine {
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(
                isEnabled: true,
                direction: direction,
                sensitivity: sensitivity
            ),
            permissions: PermissionSnapshot(
                accessibilityGranted: true,
                inputMonitoringGranted: true,
                inputMonitoringRequired: mode == .boundedHIDCorrelation
            )
        )
        engine.registerDevice(mx4Bluetooth)
        engine.registerDevice(otherMouse)
        engine.registerDevice(builtInTrackpad)
        engine.applyCalibration(
            SelectedDeviceCalibration(
                registryEntryID: mx4Bluetooth.registryEntryID,
                localSelectionKey: mx4Bluetooth.localSelectionKey,
                vendorID: mx4Bluetooth.vendorID,
                productID: mx4Bluetooth.productID,
                locationID: mx4Bluetooth.locationID,
                displayName: mx4Bluetooth.displayName,
                transport: mx4Bluetooth.transport,
                attributionMode: mode,
                hidToEventSign: hidToEventSign,
                nativeZoomVerified: true,
                calibratedAtUptimeNs: 1_000
            )
        )
        return engine
    }

    private func makeOptionsPlusEngineForScrollSequence() -> ZoomClassifierEngine {
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        engine.registerDevice(mx4Bluetooth)
        engine.registerDevice(otherMouse)
        engine.applyCalibration(SelectedDeviceCalibration(
            registryEntryID: mx4Bluetooth.registryEntryID,
            senderRegistryIDs: mx4Bluetooth.senderRegistryIDs,
            localSelectionKey: mx4Bluetooth.localSelectionKey,
            vendorID: mx4Bluetooth.vendorID, productID: mx4Bluetooth.productID,
            locationID: mx4Bluetooth.locationID, displayName: mx4Bluetooth.displayName,
            transport: mx4Bluetooth.transport, attributionMode: .hidppThumbWheelCorrelation,
            hidToEventSign: 1, hidppDeviceIndex: 1, hidppFeatureIndex: 14,
            verifiedDriverPID: 1234, nativeZoomVerified: true, calibratedAtUptimeNs: 1
        ))
        return engine
    }

    func testIndependentVerticalOnlyObservationRequiresActualUniqueDriverAndBothDirections() throws {
        var acc = VerticalSetupAccumulator(device: mx4Bluetooth, verifiedPID: 1234)
        XCTAssertTrue(VerticalCompatibilityProfile.isEligible(mx4Bluetooth))
        func raw(_ time: UInt64, _ delta: Int64, device: UInt64? = nil) -> RawHIDWheelSample {
            RawHIDWheelSample(timestampNs: time * 1_000_000,
                registryEntryID: device ?? mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: delta)
        }
        func scroll(_ time: UInt64, _ delta: Int64, pid: Int32 = 1234,
                    horizontal: Int64 = 0, momentum: Int64 = 0) -> ScrollEventSnapshot {
            ScrollEventSnapshot(timestampNs: time * 1_000_000, sourceProcessID: pid,
                isContinuous: true, momentumPhase: momentum, pointAxis1: delta, pointAxis2: horizontal)
        }
        acc.observe(scroll(101, 2, pid: 999), raw: [raw(100, 2)])
        acc.observe(scroll(101, 2, horizontal: 1), raw: [raw(100, 2)])
        acc.observe(scroll(101, 2, momentum: 2), raw: [raw(100, 2)])
        acc.observe(scroll(101, 2), raw: [raw(100, 2), raw(100, 2, device: otherMouse.registryEntryID)])
        XCTAssertEqual(acc.positive, 0)
        acc.observe(scroll(101, 2), raw: [raw(100, 2)])
        acc.observe(scroll(102, 2), raw: [raw(100, 2)])
        XCTAssertEqual(acc.positive, 1, "one raw observation at most once")
        acc.observe(scroll(201, 2), raw: [raw(200, 2)])
        acc.observe(scroll(301, -2), raw: [raw(300, -2)])
        XCTAssertNil(acc.profile(osVersionString: "test OS"))
        acc.observe(scroll(401, -2), raw: [raw(400, -2)])
        let profile = try XCTUnwrap(acc.profile(osVersionString: "test OS"))
        XCTAssertTrue(acc.isReady)
        let prefs = WheelSeePreferences(isEnabled: false, verticalCompatibilityEnabled: true,
            verticalCompatibilityProfile: profile)
        var engine = ZoomClassifierEngine(preferences: prefs,
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true,
                                            inputMonitoringRequired: true))
        engine.registerDevice(mx4Bluetooth)
        engine.reconcileVerifiedDriverContext(.uniquelyVerified(1234))
        engine.updateVerticalDriverPID(1234, currentOSVersion: "test OS")
        XCTAssertNil(engine.calibration, "no horizontal/native zoom calibration")
        XCTAssertTrue(engine.isVerticalCompatibilityReady)
        XCTAssertEqual(engine.operationalState, .disabled)
        engine.recordRawHIDSample(raw(500, 2))
        XCTAssertEqual(engine.claimVerticalCompatibilitySample(scroll(501, 2)), raw(500, 2))
        XCTAssertFalse(engine.claimVerticalCompatibility(scroll(502, 2)))
        engine.updateVerticalDriverPID(1234, currentOSVersion: "different OS")
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        engine.updateVerticalDriverPID(1234, currentOSVersion: "test OS")
        engine.reconcileVerifiedDriverContext(.ambiguous)
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        engine.reconcileVerifiedDriverContext(.uniquelyVerified(1234))
        engine.updateVerticalDriverPID(1234, currentOSVersion: "test OS")
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: false,
                                                     inputMonitoringRequired: true))
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        let decoded = try JSONDecoder().decode(WheelSeePreferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(decoded.verticalCompatibilityProfile, profile)
    }

    func testVerticalOnlyObservationRejectsSharedReceiverOrUnqualifiedMouse() {
        let receiver = DeviceFingerprint(registryEntryID: 900,
            vendorID: 0x046D, productID: 1, locationID: 1, productName: "Bolt Receiver",
            manufacturer: "Logitech", transportRaw: "USB", supportsHorizontalWheel: true,
            isBuiltInOrTrackpad: false)
        XCTAssertFalse(VerticalCompatibilityProfile.isEligible(receiver))
        var acc = VerticalSetupAccumulator(device: receiver, verifiedPID: 1234)
        acc.observe(ScrollEventSnapshot(timestampNs: 101_000_000, sourceProcessID: 1234, pointAxis1: 2),
            raw: [RawHIDWheelSample(timestampNs: 100_000_000, registryEntryID: 900, axis: .vertical, rawDelta: 2)])
        XCTAssertEqual(acc.positive, 0)
        XCTAssertNil(acc.profile(osVersionString: "test OS"))
    }

    func testVerifiedProfilesSwitchOnlyAfterDriverEpochAndRetireRawEvidence() throws {
        var engine = makeOptionsPlusEngineForScrollSequence()
        let options = try XCTUnwrap(engine.calibration)
        let direct = SelectedDeviceCalibration(registryEntryID: options.registryEntryID,
            senderRegistryIDs: options.senderRegistryIDs, localSelectionKey: options.localSelectionKey,
            vendorID: options.vendorID, productID: options.productID, locationID: options.locationID,
            displayName: options.displayName, transport: options.transport,
            attributionMode: .directSenderID, nativeZoomVerified: true, calibratedAtUptimeNs: 10,
            postDestination: options.postDestination, osVersionString: options.osVersionString)
        engine.applyCalibration(direct)
        XCTAssertEqual(engine.preferences.verifiedProfiles.count, 2)
        engine.reconcileVerifiedDriverContext(.absent)
        XCTAssertNil(engine.calibration)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 20))
        XCTAssertEqual(engine.calibration?.attributionMode, .directSenderID)
        engine.recordHIDPPThumbWheelSample(thumbReport(100, 4, .began))
        engine.reconcileVerifiedDriverContext(.uniquelyVerified(1234))
        XCTAssertNil(engine.calibration)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 101_000_000, verifiedDriverPID: 1234))
        XCTAssertEqual(engine.calibration?.attributionMode, .hidppThumbWheelCorrelation)
        if case .emitNativeZoom = engine.classify(syntheticThumb(105, phase: 1)) {
            XCTFail("stale report survived profile change")
        }
        engine.reconcileVerifiedDriverContext(.uniquelyVerified(5678))
        XCTAssertNil(engine.calibration)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 110_000_000, verifiedDriverPID: 5678))
        XCTAssertEqual(engine.calibration?.verifiedDriverPID, 5678)
        XCTAssertEqual(engine.classify(syntheticThumb(111, phase: 1, pid: 1234)),
                       .passThrough(.hidCorrelationSourceProcessMismatch))
        engine.reconcileVerifiedDriverContext(.ambiguous)
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 115_000_000, verifiedDriverPID: 5678))
        XCTAssertTrue(engine.preferences.isEnabled, "keep user intent")
        engine.reconcileVerifiedDriverContext(.absent)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 120_000_000))
        XCTAssertEqual(engine.calibration?.attributionMode, .directSenderID)
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: false, inputMonitoringGranted: false))
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 125_000_000))
        var prefs = engine.preferences
        prefs.isEnabled = false
        prefs.selectedDeviceKey = otherMouse.localSelectionKey
        engine.updatePreferences(prefs)
        XCTAssertNil(engine.preferences.autoRebindCalibration)
        XCTAssertTrue(engine.preferences.verifiedProfiles.isEmpty)
    }

    func testDriverStatusSeparatesPresenceFromCurrentAttributionAndPermission() {
        let native = MouseDriverPresence(scanComplete: true)
        XCTAssertEqual(native.displayName, "No known third-party driver detected")
        XCTAssertEqual(MouseDriverPresence().displayName, "Driver detection unavailable")
        let logi = MouseDriverPresence(scanComplete: true, optionsPlusCount: 1)
        let open = MouseDriverPresence(scanComplete: true, openLogiCount: 1)
        XCTAssertEqual(open.displayName, "OpenLogi detected — unverified")
        XCTAssertTrue(MouseDriverPresence(scanComplete: true, optionsPlusCount: 1, openLogiCount: 1)
            .displayName.contains("ambiguous"))
        let direct = MouseProfileStatus(driver: native, liveMode: .directSenderID,
            observedMode: .directSenderID, horizontalEnabled: true, horizontalActive: true,
            permissionsReady: true)
        XCTAssertEqual(direct.routeDescription, "Verified direct hardware input")
        let prepared = MouseProfileStatus(driver: logi, liveMode: .hidppThumbWheelCorrelation,
            horizontalEnabled: true, horizontalActive: true, verticalAvailable: true, permissionsReady: true)
        XCTAssertTrue(prepared.routeDescription.contains("awaiting current input"))
        XCTAssertEqual(prepared.verticalDescription, "Available, off")
        let observed = MouseProfileStatus(driver: logi, liveMode: .hidppThumbWheelCorrelation,
            observedMode: .hidppThumbWheelCorrelation, horizontalEnabled: true, horizontalActive: true,
            verticalAvailable: true, verticalEnabled: true, verticalArmed: true, permissionsReady: true)
        XCTAssertEqual(observed.routeDescription, "Verified Options+ input")
        let verticalOnly = MouseProfileStatus(driver: logi, observedMode: .hidppThumbWheelCorrelation,
            verticalAvailable: true, verticalEnabled: true, verticalArmed: true, permissionsReady: true)
        XCTAssertEqual(verticalOnly.horizontalDescription, "Off")
        XCTAssertEqual(verticalOnly.routeDescription, "Verified Options+ input")
        let missing = MouseProfileStatus(driver: open, savedMode: .hidppThumbWheelCorrelation,
            horizontalEnabled: true, verticalEnabled: true, permissionsReady: false)
        XCTAssertEqual(missing.routeDescription, "Waiting for required access")
        XCTAssertEqual(missing.verticalDescription, "Waiting for access")
    }

    func testExperimentalOpenLogiDirectModeNeverClaimsSyntheticInput() throws {
        var engine = makeOptionsPlusEngineForScrollSequence()
        let options = try XCTUnwrap(engine.calibration)
        let direct = SelectedDeviceCalibration(registryEntryID: options.registryEntryID,
            senderRegistryIDs: options.senderRegistryIDs, localSelectionKey: options.localSelectionKey,
            vendorID: options.vendorID, productID: options.productID, locationID: options.locationID,
            displayName: options.displayName, transport: options.transport,
            attributionMode: .directSenderID, nativeZoomVerified: true, calibratedAtUptimeNs: 10)
        engine.applyCalibration(direct)
        engine.reconcileVerifiedDriverContext(.openLogiCandidate)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 20))
        XCTAssertEqual(engine.calibration?.attributionMode, .directSenderID)
        for event in [
            ScrollEventSnapshot(timestampNs: 21, sourceProcessID: 999, pointAxis2: 4),
            ScrollEventSnapshot(timestampNs: 22, senderID: otherMouse.registryEntryID, pointAxis2: 4),
            ScrollEventSnapshot(timestampNs: 23, senderID: options.registryEntryID, momentumPhase: 2, pointAxis2: 4),
            ScrollEventSnapshot(timestampNs: 24, senderID: options.registryEntryID, pointAxis1: 1, pointAxis2: 4)
        ] {
            if case .emitNativeZoom = engine.classify(event) { XCTFail("Unqualified input was captured") }
        }
        let target = ScrollEventSnapshot(timestampNs: 25, senderID: options.registryEntryID, pointAxis2: 4)
        if case .emitNativeZoom = engine.classify(target) {} else { XCTFail("Verified direct input lost") }
        var prefs = engine.preferences
        prefs.verticalCompatibilityEnabled = true
        engine.updatePreferences(prefs)
        engine.updateVerticalDriverPID(1234)
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        engine.reconcileVerifiedDriverContext(.ambiguous)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 30, verifiedDriverPID: 1234))
    }

    func testVerifiedResolverDoesNotInventDirectOrUnrelatedProfiles() throws {
        let engine = makeOptionsPlusEngineForScrollSequence()
        let options = try XCTUnwrap(engine.preferences.autoRebindCalibration)
        XCTAssertNil(VerifiedProfileResolver.choose(primary: options, profiles: [], driver: .absent))
        XCTAssertNil(VerifiedProfileResolver.choose(primary: options, profiles: [], driver: .ambiguous))
        let direct = try XCTUnwrap(makeActiveEngine().preferences.autoRebindCalibration)
        XCTAssertNotNil(VerifiedProfileResolver.choose(primary: direct, profiles: [], driver: .ambiguous))
        let other = SelectedDeviceCalibration(registryEntryID: otherMouse.registryEntryID,
            localSelectionKey: otherMouse.localSelectionKey, vendorID: otherMouse.vendorID,
            productID: otherMouse.productID, locationID: otherMouse.locationID, displayName: otherMouse.displayName,
            transport: otherMouse.transport, attributionMode: .directSenderID,
            nativeZoomVerified: true, calibratedAtUptimeNs: 1)
        XCTAssertNil(VerifiedProfileResolver.choose(primary: options, profiles: [other], driver: .absent))
        XCTAssertEqual(VerifiedDriverContext(verifiedPIDs: []), .absent)
        XCTAssertEqual(VerifiedDriverContext(verifiedPIDs: [1234, 5678]), .ambiguous)
        XCTAssertEqual(VerifiedDriverContext(verifiedPIDs: [1234]), .uniquelyVerified(1234))
    }

    private func thumbReport(_ time: UInt64, _ delta: Int16, _ state: HIDPPThumbWheelGestureState) -> HIDPPThumbWheelSample {
        HIDPPThumbWheelSample(timestampNs: time * 1_000_000,
                              registryEntryID: mx4Bluetooth.registryEntryID,
                              deviceIndex: 1, featureIndex: 14, delta: delta, state: state)
    }

    private func syntheticThumb(_ time: UInt64, phase: Int64 = 2, momentum: Int64 = 0,
                                vertical: Int64 = 0, pid: Int32 = 1234) -> ScrollEventSnapshot {
        ScrollEventSnapshot(timestampNs: time * 1_000_000, sourceProcessID: pid,
                            isContinuous: true, scrollPhase: phase, momentumPhase: momentum,
                            pointAxis1: vertical, pointAxis2: 4)
    }

    func testNewThumbGestureAfterVerticalMomentumDoesNotBlockFreshBegin() {
        var engine = makeOptionsPlusEngineForScrollSequence()
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 100_000_000,
                                                   registryEntryID: mx4Bluetooth.registryEntryID,
                                                   axis: .vertical, rawDelta: 3))
        // Real vertical momentum and mixed-axis events always pass through.
        XCTAssertEqual(engine.classify(syntheticThumb(106, momentum: 2, vertical: 8)), .passThrough(.trackpadOrMomentumPhase))
        engine.recordHIDPPThumbWheelSample(thumbReport(110, 4, .began))
        // The old 50ms silence veto rejected this distinct new begin, leaking horizontal input.
        let expected = ClassificationDecision.emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 4, fixedPtDelta: 4))
        XCTAssertEqual(engine.classify(syntheticThumb(115, phase: 1)), expected)
        XCTAssertEqual(engine.classify(syntheticThumb(118)), expected)
        // A real new vertical sample after the thumbwheel beginning restores the strict veto.
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 120_000_000,
                                                   registryEntryID: mx4Bluetooth.registryEntryID,
                                                   axis: .vertical, rawDelta: 2))
        XCTAssertEqual(engine.classify(syntheticThumb(125)), .passThrough(.hidCorrelationConcurrentVerticalActivity))
        XCTAssertEqual(engine.classify(syntheticThumb(126, momentum: 2)), .passThrough(.trackpadOrMomentumPhase))
        XCTAssertEqual(engine.classify(syntheticThumb(127, vertical: 2)), .passThrough(.verticalOrMixedAxis))
        XCTAssertEqual(engine.classify(syntheticThumb(128, pid: 4321)), .passThrough(.hidCorrelationSourceProcessMismatch))
    }

    func testHIDPPDelayedReportsAndZeroBeginsCannotReopenEarlierRotation() {
        var engine = makeOptionsPlusEngineForScrollSequence()
        let expected = ClassificationDecision.emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 4, fixedPtDelta: 4))
        engine.recordHIDPPThumbWheelSample(thumbReport(100, 4, .began))
        XCTAssertEqual(engine.classify(syntheticThumb(105, phase: 1)), expected)
        engine.recordHIDPPThumbWheelSample(thumbReport(110, 0, .ended))
        XCTAssertEqual(engine.classify(syntheticThumb(112, phase: 4)), expected)
        // An old report or duplicate end cannot recreate budget.
        engine.recordHIDPPThumbWheelSample(thumbReport(100, 4, .began))
        XCTAssertEqual(engine.classify(syntheticThumb(114)), .passThrough(.hidCorrelationGestureBudgetExhausted))
        // A zero begin is not evidence that a new rotation has occurred.
        engine.recordHIDPPThumbWheelSample(thumbReport(115, 0, .began))
        XCTAssertEqual(engine.classify(syntheticThumb(116, phase: 1)), .passThrough(.hidCorrelationNoMatch))
        engine.recordHIDPPThumbWheelSample(thumbReport(117, 4, .changed))
        XCTAssertEqual(engine.classify(syntheticThumb(118, phase: 1)), expected)
        engine.recordHIDPPThumbWheelSample(thumbReport(117, 4, .changed))
        for time in 119...121 { XCTAssertEqual(engine.classify(syntheticThumb(UInt64(time))), expected) }
        XCTAssertEqual(engine.classify(syntheticThumb(122)), .passThrough(.hidCorrelationGestureBudgetExhausted))
    }

    func testFreshBeginCannotOverrideOtherDeviceOrUnprovenChange() {
        var engine = makeOptionsPlusEngineForScrollSequence()
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 100_000_000,
                                                   registryEntryID: mx4Bluetooth.registryEntryID,
                                                   axis: .vertical, rawDelta: 1))
        engine.recordHIDPPThumbWheelSample(thumbReport(110, 4, .began))
        XCTAssertEqual(engine.classify(syntheticThumb(115)), .passThrough(.hidCorrelationConcurrentVerticalActivity))
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 116_000_000,
                                                   registryEntryID: otherMouse.registryEntryID,
                                                   axis: .vertical, rawDelta: 1))
        XCTAssertEqual(engine.classify(syntheticThumb(117, phase: 1)), .passThrough(.hidCorrelationAmbiguousConcurrentDevice))
    }

    func testExperimentalVerticalCompatibilityIndependentOptInAndFailOpen() {
        var engine = makeOptionsPlusEngineForScrollSequence()
        let fresh = ScrollEventSnapshot(timestampNs: 105_000_000, sourceProcessID: 1234,
                                      isContinuous: true, scrollPhase: 1, pointAxis1: 6)
        engine.updateVerticalDriverPID(1234)
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 100_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: 2))
        XCTAssertTrue(engine.isVerticalCompatibilityAvailable, "attended profile plus live device/driver")
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        XCTAssertFalse(engine.shouldSampleVerticalGeometry(RawHIDWheelSample(timestampNs: 100_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: 2)))
        XCTAssertFalse(engine.claimVerticalCompatibility(fresh), "off by default")
        var prefs = engine.preferences
        prefs.isEnabled = false
        prefs.verticalCompatibilityEnabled = true
        engine.updatePreferences(prefs)
        engine.updateVerticalDriverPID(1234)
        XCTAssertEqual(engine.operationalState, .disabled)
        XCTAssertTrue(engine.isVerticalCompatibilityReady)
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 100_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: 2))
        for s in [
            ScrollEventSnapshot(timestampNs: 101_000_000, sourceProcessID: 1234, momentumPhase: 2, pointAxis1: 6),
            ScrollEventSnapshot(timestampNs: 102_000_000, sourceProcessID: 1234, scrollPhase: 2, pointAxis1: 6),
            ScrollEventSnapshot(timestampNs: 103_000_000, sourceProcessID: 9999, pointAxis1: 6),
            ScrollEventSnapshot(timestampNs: 104_000_000, senderID: otherMouse.registryEntryID, sourceProcessID: 1234, pointAxis1: 6),
            ScrollEventSnapshot(timestampNs: 104_000_000, sourceProcessID: 1234, pointAxis1: 6, pointAxis2: 2),
            ScrollEventSnapshot(timestampNs: 104_000_000, sourceProcessID: 1234, modifiers: .control, pointAxis1: 6)
        ] { XCTAssertFalse(engine.claimVerticalCompatibility(s)) }
        let matched = RawHIDWheelSample(timestampNs: 100_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: 2)
        XCTAssertTrue(engine.shouldSampleVerticalGeometry(matched))
        XCTAssertEqual(engine.claimVerticalCompatibilitySample(fresh), matched)
        XCTAssertFalse(engine.claimVerticalCompatibility(fresh), "one observation, one frame")
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 200_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID, axis: .vertical, rawDelta: 2))
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 201_000_000,
            registryEntryID: otherMouse.registryEntryID, axis: .vertical, rawDelta: 2))
        XCTAssertFalse(engine.claimVerticalCompatibility(ScrollEventSnapshot(timestampNs: 205_000_000, sourceProcessID: 1234, pointAxis1: 6)))
        engine.invalidate(reason: .permissionRevoked)
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        engine.updateVerticalDriverPID(1234)
        XCTAssertTrue(engine.isVerticalCompatibilityReady)
        engine.invalidate(reason: .tapDisabledRepeatedly)
        XCTAssertFalse(engine.preferences.verticalCompatibilityEnabled)
        XCTAssertFalse(engine.isVerticalCompatibilityReady)
        var direct = makeActiveEngine()
        direct.updateVerticalDriverPID(1234)
        XCTAssertFalse(direct.isVerticalCompatibilityAvailable, "process alone is not applicable")
    }

    func testVerticalLocationPolicyRequiresVerifiedMeaningfulDeviation() {
        XCTAssertTrue(VerticalLocationPolicy.isFreshEvent(timestampNs: 1, nowNs: 25_000_001))
        XCTAssertFalse(VerticalLocationPolicy.isFreshEvent(timestampNs: 1, nowNs: 25_000_002))
        XCTAssertFalse(VerticalLocationPolicy.isFreshEvent(timestampNs: 0, nowNs: 1))
        XCTAssertFalse(VerticalLocationPolicy.isFreshEvent(timestampNs: 2, nowNs: 1))
        let geometry = VerticalZoomGeometry(display: CGRect(x: 0, y: 0, width: 1000, height: 800),
            center: CGPoint(x: 500, y: 400), factor: 2)
        let physical = CGPoint(x: 200, y: 200)
        XCTAssertEqual(VerticalLocationPolicy.geometryTarget(event: physical, physical: physical, geometry: geometry),
                       CGPoint(x: 350, y: 300))
        XCTAssertNil(VerticalLocationPolicy.geometryTarget(event: CGPoint(x: 350, y: 300),
            physical: physical, geometry: geometry), "already mapped event must never map twice")
        XCTAssertNil(VerticalLocationPolicy.geometryTarget(event: CGPoint(x: 500, y: 400),
            physical: CGPoint(x: 500, y: 400), geometry: geometry))
        XCTAssertNil(VerticalLocationPolicy.geometryTarget(event: CGPoint(x: Double.nan, y: 50),
            physical: physical, geometry: geometry))
    }

    func testFullScreenZoomGeometryValidationAndEdges() {
        let display = CGRect(x: 0, y: 0, width: 3024, height: 1964)
        func geometry(_ x: Double, _ y: Double, _ factor: Double, _ frame: CGRect = .init(x: 0, y: 0, width: 3024, height: 1964)) -> VerticalZoomGeometry {
            VerticalZoomGeometry(display: frame, center: CGPoint(x: x, y: y), factor: factor)
        }
        let central = geometry(1512, 982, 2)
        XCTAssertEqual(central.map(physical: .zero), CGPoint(x: 756, y: 491))
        XCTAssertEqual(central.map(physical: CGPoint(x: 3024, y: 1964)), CGPoint(x: 2268, y: 1473))
        XCTAssertEqual(central.map(physical: CGPoint(x: 1512, y: 982)), CGPoint(x: 1512, y: 982))
        // Measured edge geometry from MIT RectZones PR27; rounding tolerance.
        XCTAssertEqual(geometry(1512, 340, 2.88).map(physical: CGPoint(x: 1512, y: 0)), CGPoint(x: 1512, y: 0))
        XCTAssertEqual(geometry(2280, 1104, 2.032).map(physical: CGPoint(x: 3024, y: 1104))?.x, 3024)
        let offsetDisplay = CGRect(x: 3024, y: 0, width: 1920, height: 1080)
        XCTAssertEqual(geometry(3984, 540, 2, offsetDisplay).map(physical: CGPoint(x: 3024, y: 0)),
                       CGPoint(x: 3504, y: 270))
        for invalid in [geometry(1512, 982, 1), geometry(1512, 982, 0), geometry(1512, 982, .infinity),
                        geometry(1512, 982, 100), geometry(.nan, 982, 2), geometry(50, 50, 2),
                        geometry(1512, 982, 2, .zero)] {
            XCTAssertNil(invalid.map(physical: CGPoint(x: 1512, y: 982)))
        }
        XCTAssertNil(central.map(physical: CGPoint(x: -10, y: 0)))
        XCTAssertNil(central.map(physical: CGPoint(x: Double.infinity, y: 0)))
        XCTAssertTrue(central.isConsistent(with: geometry(1512.5, 982.5, 2.0001)))
        XCTAssertFalse(central.isConsistent(with: geometry(1514, 982, 2)))
        XCTAssertFalse(central.isConsistent(with: geometry(1512, 982, 2.1)))
        XCTAssertFalse(central.isConsistent(with: geometry(1512, 982, 2, display.offsetBy(dx: 1, dy: 0))))
    }

    func testUpgradePermissionMismatchAndReadyStateAreIndependent() {
        var engine = makeOptionsPlusEngineForScrollSequence()
        let saved = engine.preferences.autoRebindCalibration
        let missing = PermissionSnapshot(accessibilityGranted: true, cgListenGranted: true,
            hidListenAccess: .denied, inputMonitoringRequired: true, inputMonitoringReady: true)
        XCTAssertFalse(missing.inputMonitoringGranted)
        XCTAssertTrue(missing.missingRequiredInputMonitoring)
        XCTAssertFalse(missing.inputMonitoringReady)
        engine.updatePermissions(missing)
        XCTAssertEqual(engine.operationalState, .permissionRequired(missing))
        XCTAssertNil(engine.calibration)
        XCTAssertTrue(engine.preferences.isEnabled)
        XCTAssertEqual(engine.preferences.autoRebindCalibration, saved)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 2_000, verifiedDriverPID: 1234))
        let grantedNotReady = PermissionSnapshot(accessibilityGranted: true, cgListenGranted: true,
            hidListenAccess: .granted, inputMonitoringRequired: true, inputMonitoringReady: false)
        engine.updatePermissions(grantedNotReady)
        XCTAssertTrue(grantedNotReady.isAuthorizedForActiveTap)
        XCTAssertFalse(grantedNotReady.isReadyForActiveTap)
        XCTAssertEqual(engine.operationalState, .monitoringUnavailable)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 3_000, verifiedDriverPID: 1234))
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: true, cgListenGranted: true,
            hidListenAccess: .granted, inputMonitoringRequired: true, inputMonitoringReady: true))
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 4_000, verifiedDriverPID: 1234))
        XCTAssertEqual(engine.operationalState, .active)
        // No saved authorization may survive a grant mismatch in the other direction.
        let missingCG = PermissionSnapshot(accessibilityGranted: true, cgListenGranted: false,
            hidListenAccess: .granted, inputMonitoringRequired: true, inputMonitoringReady: true)
        engine.updatePermissions(missingCG)
        XCTAssertEqual(engine.operationalState, .permissionRequired(missingCG))
        XCTAssertNil(engine.calibration)
        // Direct sender mode can continue without optional raw-device access.
        var direct = makeActiveEngine()
        direct.updatePermissions(PermissionSnapshot(accessibilityGranted: true, cgListenGranted: false,
            hidListenAccess: .unknown))
        XCTAssertEqual(direct.operationalState, .active)
    }

    func testInputMonitorRecoveryDoesNotPromptOrRestartInLoop() {
        var policy = InputMonitorRecoveryPolicy()
        XCTAssertEqual(policy.next(granted: false, live: false), .none)
        XCTAssertEqual(policy.next(granted: true, live: false), .start)
        for _ in 0..<100 { XCTAssertEqual(policy.next(granted: true, live: false), .none) }
        XCTAssertEqual(policy.next(granted: true, live: false, explicitRetry: true), .start)
        XCTAssertEqual(policy.next(granted: true, live: true), .none)
        XCTAssertEqual(policy.next(granted: false, live: true), .stop)
        for _ in 0..<100 { XCTAssertEqual(policy.next(granted: false, live: false), .none) }
        XCTAssertEqual(policy.next(granted: true, live: false), .start)
        XCTAssertEqual(policy.next(granted: true, live: true), .none)
        XCTAssertEqual(policy.next(granted: true, live: false), .start)
    }

    func testBoundedCalibrationRebindsOnlyWithLiveUniqueMouseAndInputMonitoring() {
        var engine = makeActiveEngine(mode: .boundedHIDCorrelation)
        let persisted = engine.preferences
        XCTAssertEqual(persisted.autoRebindCalibration?.registryEntryID, 0)
        XCTAssertNotNil(persisted.autoRebindCalibration)

        let fresh = DeviceFingerprint(
            registryEntryID: 777, vendorID: mx4Bluetooth.vendorID, productID: mx4Bluetooth.productID,
            locationID: mx4Bluetooth.locationID, productName: mx4Bluetooth.productName,
            manufacturer: mx4Bluetooth.manufacturer, transportRaw: mx4Bluetooth.transportRaw,
            supportsHorizontalWheel: true
        )
        engine = ZoomClassifierEngine(preferences: persisted, permissions: PermissionSnapshot(
            accessibilityGranted: true, inputMonitoringGranted: false, inputMonitoringRequired: true
        ))
        engine.registerDevice(fresh)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 10))
        engine.updatePermissions(PermissionSnapshot(
            accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true
        ))
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 20))
        XCTAssertEqual(engine.calibration?.registryEntryID, fresh.registryEntryID)
        // No old or missing raw evidence can trigger a zoom after reconnect.
        XCTAssertEqual(engine.classify(ScrollEventSnapshot(timestampNs: 30, senderID: 0, lineAxis2: 1)),
                       .passThrough(.hidCorrelationNoMatch))
        engine.recordRawHIDSample(RawHIDWheelSample(timestampNs: 40, registryEntryID: fresh.registryEntryID,
                                                  axis: .horizontal, rawDelta: 1))
        XCTAssertEqual(engine.classify(ScrollEventSnapshot(timestampNs: 50, senderID: 0, lineAxis2: 1)),
                       .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: 1, fixedPtDelta: 1)))
    }

    func testCancelledCalibrationRestoresSavedIntentWithoutStaleLiveIDs() {
        var engine = makeActiveEngine()
        let previous = engine.preferences
        engine.invalidate(reason: .userDisabled)
        engine.restoreCalibrationPreferences(previous)
        XCTAssertTrue(engine.preferences.isEnabled)
        XCTAssertNil(engine.calibration)
        XCTAssertNotNil(engine.preferences.autoRebindCalibration)
        XCTAssertFalse(engine.operationalState.isActive)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 100))
        XCTAssertTrue(engine.operationalState.isActive)
    }

    // MARK: - 1. Authoritative unit selection, precision, carry, and reversal

    func testSingleAuthoritativeUnitNeverSumsOverlappingFields() {
        // Continuous event where line=1, point=12, fixedPt=1.25: must use point=12 ONLY (not 1+12+1.25).
        var normalizer = DeltaNormalizer()
        let snap = ScrollEventSnapshot(
            timestampNs: 10_000_000,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: true,
            lineAxis2: 1,
            pointAxis2: 12,
            fixedPtAxis2: 1.25
        )
        let outcome = normalizer.normalize(snapshot: snap, direction: .normal, sensitivity: 1.0)
        XCTAssertEqual(outcome, .emit(NormalizedZoomDelta(isContinuous: true, primaryDelta: 12, fixedPtDelta: 12.0)))

        // Discrete event where line=1, fixedPt=0.5: uses fixedPt=0.5 ONLY, accumulates across two ticks -> 1.
        normalizer.reset()
        let fine1 = ScrollEventSnapshot(
            timestampNs: 20_000_000,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: false,
            lineAxis2: 1,
            pointAxis2: 10,
            fixedPtAxis2: 0.5
        )
        XCTAssertEqual(
            normalizer.normalize(snapshot: fine1, direction: .normal, sensitivity: 1.0),
            .absorbSubUnitCarry
        )
        let fine2 = ScrollEventSnapshot(
            timestampNs: 30_000_000,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: false,
            lineAxis2: 1,
            pointAxis2: 10,
            fixedPtAxis2: 0.5
        )
        XCTAssertEqual(
            normalizer.normalize(snapshot: fine2, direction: .normal, sensitivity: 1.0),
            .emit(NormalizedZoomDelta(isContinuous: false, primaryDelta: 1, fixedPtDelta: 1.0))
        )
    }

    func testExtremeFiniteHorizontalInputClampsBeforeIntegerConversion() {
        let cases: [(Int64, Int32)] = [(Int64.max, 500), (Int64.min, -500)]
        for (raw, expected) in cases {
            var normalizer = DeltaNormalizer()
            let event = ScrollEventSnapshot(timestampNs: 1, isContinuous: true, pointAxis2: raw)
            XCTAssertEqual(normalizer.normalize(snapshot: event, direction: .normal, sensitivity: 5),
                .emit(NormalizedZoomDelta(isContinuous: true, primaryDelta: expected, fixedPtDelta: Double(expected))))
            XCTAssertEqual(normalizer.fractionalCarry, 0)
        }
        for value in [Double.greatestFiniteMagnitude, -Double.greatestFiniteMagnitude] {
            var normalizer = DeltaNormalizer()
            let event = ScrollEventSnapshot(timestampNs: 1, fixedPtAxis2: value)
            let expected: Int32 = value > 0 ? 500 : -500
            XCTAssertEqual(normalizer.normalize(snapshot: event, direction: .normal, sensitivity: 1),
                .emit(NormalizedZoomDelta(isContinuous: false, primaryDelta: expected, fixedPtDelta: Double(expected))))
            XCTAssertEqual(normalizer.fractionalCarry, 0)
        }
    }

    func testFractionalCarryResetsImmediatelyOnDirectionReversalAndIdleGap() {
        var normalizer = DeltaNormalizer(idleResetNs: 250_000_000)

        // Accumulate +0.7
        let pos1 = ScrollEventSnapshot(timestampNs: 1_000_000, isContinuous: false, fixedPtAxis2: 0.7)
        XCTAssertEqual(normalizer.normalize(snapshot: pos1, direction: .normal, sensitivity: 1.0), .absorbSubUnitCarry)
        XCTAssertEqual(normalizer.fractionalCarry, 0.7, accuracy: 1e-9)

        // Immediate reversal (-0.7) MUST drop +0.7 carry instead of cancelling to 0.0!
        let neg1 = ScrollEventSnapshot(timestampNs: 5_000_000, isContinuous: false, fixedPtAxis2: -0.7)
        XCTAssertEqual(normalizer.normalize(snapshot: neg1, direction: .normal, sensitivity: 1.0), .absorbSubUnitCarry)
        XCTAssertEqual(normalizer.fractionalCarry, -0.7, accuracy: 1e-9)

        // Next -0.4 crosses -1.0 -> emits -1 cleanly with -0.1 carry.
        let neg2 = ScrollEventSnapshot(timestampNs: 10_000_000, isContinuous: false, fixedPtAxis2: -0.4)
        XCTAssertEqual(
            normalizer.normalize(snapshot: neg2, direction: .normal, sensitivity: 1.0),
            .emit(NormalizedZoomDelta(isContinuous: false, primaryDelta: -1, fixedPtDelta: -1.0))
        )
        XCTAssertEqual(normalizer.fractionalCarry, -0.1, accuracy: 1e-9)

        // After idle gap (> 250 ms), residual -0.1 is cleared.
        let negAfterIdle = ScrollEventSnapshot(timestampNs: 400_000_000, isContinuous: false, fixedPtAxis2: -0.95)
        XCTAssertEqual(
            normalizer.normalize(snapshot: negAfterIdle, direction: .normal, sensitivity: 1.0),
            .absorbSubUnitCarry
        )
        XCTAssertEqual(normalizer.fractionalCarry, -0.95, accuracy: 1e-9)
    }

    func testDirectionAndSensitivitySettings() {
        var engine = makeActiveEngine(direction: .inverted, sensitivity: 2.0)
        let snap = ScrollEventSnapshot(
            timestampNs: 1_000_000,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: true,
            pointAxis2: 5
        )
        XCTAssertEqual(
            engine.classify(snap),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -10, fixedPtDelta: -10.0))
        )
    }

    // MARK: - 2. Recursion guard, isolation, and fail-open invariants

    func testSelfGeneratedOriginMarkerAndNativeZoomEventsNeverRecurse() {
        var engine = makeActiveEngine()

        let selfEvent = ScrollEventSnapshot(
            timestampNs: 1_000_000,
            eventTypeField55: 22,
            userData: WheelSeeEventConstants.originMarker,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: true,
            pointAxis2: 8
        )
        XCTAssertEqual(engine.classify(selfEvent), .passThrough(.selfGeneratedOriginMarker))
        XCTAssertEqual(engine.counters.selfEventsIgnored, 1)

        let zoomTypeEvent = ScrollEventSnapshot(
            timestampNs: 2_000_000,
            eventTypeField55: WheelSeeEventConstants.nativeZoomEventType,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: true,
            pointAxis2: 8
        )
        XCTAssertEqual(engine.classify(zoomTypeEvent), .passThrough(.alreadyNativeZoomOrGestureEvent))

        let gestureTypeEvent = ScrollEventSnapshot(
            timestampNs: 3_000_000,
            eventTypeField55: WheelSeeEventConstants.gestureEventType,
            senderID: mx4Bluetooth.registryEntryID,
            isContinuous: true,
            pointAxis2: 8
        )
        XCTAssertEqual(engine.classify(gestureTypeEvent), .passThrough(.alreadyNativeZoomOrGestureEvent))
    }

    func testNonTargetInputsAlwaysPassThroughUnchanged() {
        var engine = makeActiveEngine()

        // Main vertical wheel from selected mouse
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 10, senderID: mx4Bluetooth.registryEntryID, lineAxis1: 3)),
            .passThrough(.verticalOrMixedAxis)
        )
        // Mixed vertical + horizontal from selected mouse
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 20, senderID: mx4Bluetooth.registryEntryID, lineAxis1: 1, lineAxis2: 2)),
            .passThrough(.verticalOrMixedAxis)
        )
        // Shift + vertical translated to horizontal by macOS
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 30, senderID: mx4Bluetooth.registryEntryID, modifiers: .shift, lineAxis2: 2)),
            .passThrough(.modifierKeyHeld)
        )
        // Native Control + wheel
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 40, senderID: mx4Bluetooth.registryEntryID, modifiers: .control, lineAxis2: 2)),
            .passThrough(.modifierKeyHeld)
        )
        // Trackpad phase / momentum
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 50, senderID: mx4Bluetooth.registryEntryID, isContinuous: true, scrollPhase: 2, pointAxis2: 6)),
            .passThrough(.trackpadOrMomentumPhase)
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 60, senderID: mx4Bluetooth.registryEntryID, isContinuous: true, momentumPhase: 2, pointAxis2: 6)),
            .passThrough(.trackpadOrMomentumPhase)
        )
        // Other mouse horizontal wheel
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 70, senderID: otherMouse.registryEntryID, lineAxis2: 2)),
            .passThrough(.unselectedOrUnknownSender)
        )
        // Driver synthesized (senderID == 0) when calibrated for directSenderID
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 80, senderID: 0, sourceProcessID: 4242, lineAxis2: 2)),
            .passThrough(.unselectedOrUnknownSender)
        )
        // Zero horizontal delta
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 90, senderID: mx4Bluetooth.registryEntryID, lineAxis2: 0)),
            .passThrough(.zeroHorizontalDelta)
        )
    }

    // MARK: - 3. Bounded nonexclusive HID correlation and collision protection

    func testBoundedHIDCorrelationRequiresFreshExclusiveOneToOneMatch() {
        var engine = makeActiveEngine(mode: .boundedHIDCorrelation, hidToEventSign: 1)

        // Without raw HID sample -> fail open
        let noHID = ScrollEventSnapshot(timestampNs: 100_000_000, senderID: 0, isContinuous: true, pointAxis2: 6)
        XCTAssertEqual(engine.classify(noHID), .passThrough(.hidCorrelationNoMatch))

        // Fresh raw HID sample from selected device within 25 ms -> accepted once (1:1 consumption)
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 110_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        let matched = ScrollEventSnapshot(timestampNs: 115_000_000, senderID: 0, isContinuous: true, pointAxis2: 6)
        XCTAssertEqual(
            engine.classify(matched),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 6, fixedPtDelta: 6.0))
        )

        // Second CGEvent reusing same consumed HID sample MUST fail open
        let duplicate = ScrollEventSnapshot(timestampNs: 116_000_000, senderID: 0, isContinuous: true, pointAxis2: 6)
        XCTAssertEqual(engine.classify(duplicate), .passThrough(.hidCorrelationNoMatch))

        // Concurrent activity from other mouse within 50 ms MUST fail open even if target also ticked
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 200_000_000,
            registryEntryID: otherMouse.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 205_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        let ambiguous = ScrollEventSnapshot(timestampNs: 210_000_000, senderID: 0, isContinuous: true, pointAxis2: 5)
        XCTAssertEqual(engine.classify(ambiguous), .passThrough(.hidCorrelationAmbiguousConcurrentDevice))

        // Stale HID sample (> 25 ms old) MUST fail open
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 500_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        let stale = ScrollEventSnapshot(timestampNs: 530_000_000, senderID: 0, isContinuous: true, pointAxis2: 5)
        XCTAssertEqual(engine.classify(stale), .passThrough(.hidCorrelationNoMatch))

        // Opposite sign vs calibrated hidToEventSign MUST fail open
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 600_000_000,
            registryEntryID: mx4Bluetooth.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        let wrongSign = ScrollEventSnapshot(timestampNs: 605_000_000, senderID: 0, isContinuous: true, pointAxis2: -5)
        XCTAssertEqual(engine.classify(wrongSign), .passThrough(.hidCorrelationSignMismatch))
    }

    // MARK: - 4. Lifecycle, invalidation, permission revocation, and bounded tap recovery

    func testLifecycleInvalidationOnDisconnectSleepPermissionRevocationAndRouteFailure() {
        var engine = makeActiveEngine()
        XCTAssertEqual(engine.operationalState, .active)

        // Disconnect invalidates calibration and fails open
        engine.unregisterDevice(registryEntryID: mx4Bluetooth.registryEntryID)
        XCTAssertNil(engine.calibration)
        if case .deviceUnavailable = engine.operationalState {
            // expected
        } else {
            XCTFail("Expected deviceUnavailable, got \(engine.operationalState)")
        }
        let scroll = ScrollEventSnapshot(timestampNs: 1_000, senderID: mx4Bluetooth.registryEntryID, lineAxis2: 2)
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))

        // Re-register & re-calibrate -> active, then sleep invalidates stale registry ID
        engine = makeActiveEngine()
        engine.invalidate(reason: .systemSleep)
        XCTAssertEqual(engine.operationalState, .awaitingCalibration)
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))

        // Permission revocation fails open immediately AND invalidates stale active calibration.
        engine = makeActiveEngine()
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: false, inputMonitoringGranted: true))
        XCTAssertNil(engine.calibration)
        if case .permissionRequired = engine.operationalState {
            // expected
        } else {
            XCTFail("Expected permissionRequired, got \(engine.operationalState)")
        }
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))

        // Re-granting permission MUST NOT silently rearm stale calibration until fresh rebind/calibration.
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true))
        XCTAssertNil(engine.calibration)
        XCTAssertEqual(engine.operationalState, .awaitingCalibration)
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 2_000))
        XCTAssertEqual(engine.operationalState, .active)

        // Native route failure disarms immediately and marks calibration unverified
        engine = makeActiveEngine()
        engine.invalidate(reason: .nativeRouteFailed)
        if case .routeUnqualified = engine.operationalState {
            // expected
        } else {
            XCTFail("Expected routeUnqualified, got \(engine.operationalState)")
        }
        XCTAssertEqual(engine.calibration?.nativeZoomVerified, false)
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))
    }

    func testBoundedTapRecoveryDisarmsAfterRepeatedDisables() {
        var engine = makeActiveEngine()
        for i in 1...5 {
            XCTAssertTrue(engine.handleTapDisabled(at: UInt64(i) * 1_000_000_000))
        }
        // 6th disable within 10s window exhausts recovery budget -> disarms cleanly
        XCTAssertFalse(engine.handleTapDisabled(at: 6_000_000_000))
        XCTAssertFalse(engine.preferences.isEnabled)
        if case .error = engine.operationalState {
            // expected
        } else {
            XCTFail("Expected error state after repeated tap disables, got \(engine.operationalState)")
        }
    }

    func testDriverKitDescendantEventServiceSenderIDMatchesSelectedDeviceOnly() {
        // Real macOS DriverKit topology observed on MX Master 4 via Logi Bolt:
        // IOHIDDeviceGetService() returns AppleUserUSBHostHIDDevice (0x10002AB48),
        // while IOHIDEventGetSenderID() returns its descendant AppleUserHIDEventDriver (0x10002AB5A).
        let boltDevice = DeviceFingerprint(
            registryEntryID: 0x10002AB48,
            senderRegistryIDs: [0x10002AB48, 0x10002AB5A],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true,
            isBuiltInOrTrackpad: false
        )

        var acc = CalibrationAccumulator(targetDevice: boltDevice)
        acc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 10_000_000, senderID: 0x10002AB5A, isContinuous: false, lineAxis2: -1, pointAxis2: -4, fixedPtAxis2: -0.396),
            recentHIDSamples: []
        )
        acc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 20_000_000, senderID: 0x10002AB5A, isContinuous: false, lineAxis2: -1, pointAxis2: -13, fixedPtAxis2: -1.270),
            recentHIDSamples: []
        )
        guard let cal = acc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 30_000_000) else {
            return XCTFail("Expected directSenderID calibration for DriverKit descendant senderID")
        }
        XCTAssertEqual(cal.attributionMode, .directSenderID)
        XCTAssertTrue(cal.matchesSenderID(0x10002AB5A))
        XCTAssertFalse(cal.matchesSenderID(0x100033FCD))

        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true)
        )
        engine.registerDevice(boltDevice)
        engine.applyCalibration(cal)
        XCTAssertEqual(engine.operationalState, .active)

        let targetEvent = ScrollEventSnapshot(
            timestampNs: 40_000_000,
            senderID: 0x10002AB5A,
            isContinuous: false,
            lineAxis2: -2,
            pointAxis2: -27,
            fixedPtAxis2: -2.667
        )
        XCTAssertEqual(
            engine.classify(targetEvent),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: -2, fixedPtDelta: -2.0))
        )

        let otherSenderEvent = ScrollEventSnapshot(
            timestampNs: 45_000_000,
            senderID: 0x100033FCD,
            isContinuous: false,
            lineAxis2: -2,
            pointAxis2: -27,
            fixedPtAxis2: -2.667
        )
        XCTAssertEqual(engine.classify(otherSenderEvent), .passThrough(.unselectedOrUnknownSender))
    }

    func testHIDPPPacketFramingDiscoveryAndThumbWheel0x2150Decoding() throws {
        // Read-only IRoot.getFeature(0x2150) request uses 20-byte long report with rotating softwareID.
        let req = HIDPPPacket.readOnlyGetFeatureRequest(deviceIndex: 1, featureID: 0x2150, softwareID: 0x0B)
        let reqBytes = [UInt8](req)
        XCTAssertEqual(reqBytes.count, 20)
        XCTAssertEqual(reqBytes[0], 0x11)
        XCTAssertEqual(reqBytes[1], 1)
        XCTAssertEqual(reqBytes[2], 0x00) // IRoot
        XCTAssertEqual(reqBytes[3], 0x0B) // function 0, softwareID 0x0B
        XCTAssertEqual(Array(reqBytes[4...6]), [0x21, 0x50, 0x00])

        func padLong(_ prefix: [UInt8]) -> Data {
            var bytes = prefix
            if bytes.count < 20 { bytes.append(contentsOf: repeatElement(UInt8(0), count: 20 - bytes.count)) }
            return Data(bytes)
        }

        // Strict framing validation: reject truncated long (< 20B), truncated short (< 7B),
        // unrelated report IDs (0x01, 0x20), and mismatched reportID vs leading byte.
        XCTAssertNil(HIDPPPacket.parse(Data([0x11, 0x01, 0x00, 0x0B, 0x0E, 0x00, 0x00])))
        XCTAssertNil(HIDPPPacket.parse(Data([0x10, 0x01, 0x41, 0x04, 0x21, 0x2D])))
        XCTAssertNil(HIDPPPacket.parse(Data([0x01, 0x01, 0x0E, 0x00, 0x00, 0x01, 0x00]), reportID: 0x01))
        XCTAssertNil(HIDPPPacket.parse(padLong([0x11, 0x01, 0x00, 0x0B]), reportID: 0x10))

        // Valid stripped-report-ID transport framing (19 bytes with IOKit reportID == 0x11).
        var strippedLong = [UInt8](repeating: 0, count: 19)
        strippedLong[0] = 0x01; strippedLong[1] = 0x0E; strippedLong[2] = 0x00; strippedLong[4] = 0x04; strippedLong[7] = 0x02
        let strippedPacket = try XCTUnwrap(HIDPPPacket.parse(Data(strippedLong), reportID: 0x11))
        XCTAssertEqual(strippedPacket.reportID, 0x11)
        XCTAssertEqual(strippedPacket.deviceIndex, 1)
        XCTAssertEqual(strippedPacket.featureIndex, 0x0E)

        // Matching 20-byte IRoot reply for slot 1, softwareID 0x0B discovers feature index 0x0E.
        let reply = try XCTUnwrap(HIDPPPacket.parse(padLong([0x11, 0x01, 0x00, 0x0B, 0x0E, 0x00, 0x00]), reportID: 0x11))
        XCTAssertTrue(reply.answersReadOnlyGetFeature(deviceIndex: 1, softwareID: 0x0B))
        XCTAssertFalse(reply.answersReadOnlyGetFeature(deviceIndex: 1, softwareID: 0x0C))
        XCTAssertFalse(reply.answersReadOnlyGetFeature(deviceIndex: 2, softwareID: 0x0B))
        XCTAssertEqual(reply.discoveredFeatureIndex, 0x0E)

        // Bolt empty-slot HID++ 1.0 error (7-byte short report 0x8F) answers our query with nil featureIndex.
        let boltErr = try XCTUnwrap(HIDPPPacket.parse(Data([0x10, 0x02, 0x8F, 0x00, 0x0B, 0x09, 0x00]), reportID: 0x10))
        XCTAssertTrue(boltErr.isError)
        XCTAssertEqual(boltErr.errorCode, 0x09)
        XCTAssertTrue(boltErr.answersReadOnlyGetFeature(deviceIndex: 2, softwareID: 0x0B))
        XCTAssertNil(boltErr.discoveredFeatureIndex)

        // Device connection notification (7-byte short 0x41) bit 6 clear = link established, set = asleep/disconnected.
        let linkUp = try XCTUnwrap(HIDPPPacket.parse(Data([0x10, 0x01, 0x41, 0x04, 0x21, 0x2D, 0x40]), reportID: 0x10))
        XCTAssertTrue(linkUp.isDeviceConnectionNotification)
        XCTAssertTrue(linkUp.reportsEstablishedLink)
        let linkDown = try XCTUnwrap(HIDPPPacket.parse(Data([0x10, 0x01, 0x41, 0x04, 0x61, 0x2D, 0x40]), reportID: 0x10))
        XCTAssertTrue(linkDown.isDeviceConnectionNotification)
        XCTAssertFalse(linkDown.reportsEstablishedLink)

        // Valid 20-byte 0x2150 thumbwheel notification (signed negative 16-bit delta = -12 = 0xFFF4, state = changed(2)).
        let twPacket = try XCTUnwrap(HIDPPPacket.parse(padLong([0x11, 0x01, 0x0E, 0x00, 0xFF, 0xF4, 0x00, 0x00, 0x02, 0x00]), reportID: 0x11))
        let report = try XCTUnwrap(HIDPPThumbWheelReport(packet: twPacket, expectedDeviceIndex: 1, expectedFeatureIndex: 0x0E))
        XCTAssertEqual(report.delta, -12)
        XCTAssertEqual(report.state, .changed)

        // Unrelated feature (e.g., battery at 0x07), wrong slot (keyboard at slot 2), or reply (swID != 0) MUST be rejected!
        let batteryPacket = try XCTUnwrap(HIDPPPacket.parse(padLong([0x11, 0x01, 0x07, 0x00, 0x55, 0x00, 0x00, 0x00, 0x02, 0x00]), reportID: 0x11))
        XCTAssertNil(HIDPPThumbWheelReport(packet: batteryPacket, expectedDeviceIndex: 1, expectedFeatureIndex: 0x0E))
        let keyboardSlotPacket = try XCTUnwrap(HIDPPPacket.parse(padLong([0x11, 0x02, 0x0E, 0x00, 0x00, 0x04, 0x00, 0x00, 0x02, 0x00]), reportID: 0x11))
        XCTAssertNil(HIDPPThumbWheelReport(packet: keyboardSlotPacket, expectedDeviceIndex: 1, expectedFeatureIndex: 0x0E))
        let replyPacket = try XCTUnwrap(HIDPPPacket.parse(padLong([0x11, 0x01, 0x0E, 0x01, 0x00, 0x04, 0x00, 0x00, 0x02, 0x00]), reportID: 0x11))
        XCTAssertNil(HIDPPThumbWheelReport(packet: replyPacket, expectedDeviceIndex: 1, expectedFeatureIndex: 0x0E))
    }

    func testLogiOptionsPlusHIDPP0x2150CorrelationInterpolationSignReversalAndIsolation() {
        let boltDevice = DeviceFingerprint(
            registryEntryID: 0x10003C294,
            senderRegistryIDs: [0x10003C294, 0x10003C2B0],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x02100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let optionsPlusPID: Int32 = 43504
        let unrelatedAppPID: Int32 = 99123

        // Calibrate using genuine decoded 0x2150 samples (slot 1, discovered feature 0x0E)
        // AND independently verified Options+ provenance (pid 43504).
        var acc = CalibrationAccumulator(targetDevice: boltDevice, verifiedDriverPIDs: [optionsPlusPID])
        let hidpp1 = HIDPPThumbWheelSample(
            timestampNs: 100_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .began
        )
        let hidpp2 = HIDPPThumbWheelSample(
            timestampNs: 120_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 6,
            state: .changed
        )
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 108_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 1,
                pointAxis2: -4
            ),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1]
        )
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 128_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: -6
            ),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1, hidpp2]
        )
        // Trackpad swipe during calibration (senderID != 0, phase=2) must NOT pollute calibration.
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 130_000_000,
                senderID: 0x100033FCD,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 3
            ),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1, hidpp2]
        )
        // Reversal-overlap frame during calibration still succeeds (>= 75% majority).
        let hidpp3 = HIDPPThumbWheelSample(
            timestampNs: 132_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .changed
        )
        let hidpp4 = HIDPPThumbWheelSample(
            timestampNs: 135_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: -3,
            state: .changed
        )
        acc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 134_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -4),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1, hidpp2, hidpp3]
        )
        acc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 136_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -2),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1, hidpp2, hidpp3, hidpp4]
        )
        acc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 138_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: 3),
            recentHIDSamples: [],
            recentHIDPPSamples: [hidpp1, hidpp2, hidpp3, hidpp4]
        )

        guard let cal = acc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 140_000_000) else {
            return XCTFail("Expected hidppThumbWheelCorrelation calibration for Options+ Bolt")
        }
        XCTAssertEqual(cal.attributionMode, .hidppThumbWheelCorrelation)
        XCTAssertEqual(cal.hidppDeviceIndex, 1)
        XCTAssertEqual(cal.hidppFeatureIndex, 0x0E)
        XCTAssertEqual(cal.verifiedDriverPID, optionsPlusPID)
        XCTAssertEqual(cal.hidToEventSign, -1)

        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        engine.registerDevice(boltDevice)
        engine.applyCalibration(cal)
        XCTAssertEqual(engine.operationalState, .active)

        // Without any 0x2150 thumbwheel gesture, even an Options+-PID sender-0 scroll MUST fail open (PID alone is never sufficient)!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 180_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: -5
            )),
            .passThrough(.hidCorrelationNoMatch)
        )

        // One 0x2150 rotation (+5, began) produces Options+ interpolated frames (-4, -5).
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 200_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 5,
            state: .began
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 208_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 1,
                pointAxis2: -4
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -4, fixedPtDelta: -4.0))
        )

        // CRITICAL ADVERSARIAL TEST: Unrelated SAME-DIRECTION continuous sender-0 scroll
        // during an active 0x2150 gesture MUST fail open!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 212_000_000,
                senderID: 0,
                sourceProcessID: unrelatedAppPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: -4
            )),
            .passThrough(.hidCorrelationSourceProcessMismatch)
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 213_000_000,
                senderID: 0,
                sourceProcessID: 0,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: -4
            )),
            .passThrough(.hidCorrelationSourceProcessMismatch)
        )

        // Second legitimate Options+ frame in same report budget passes; frames 3 & 4 pass; frame 5 exhausts budget!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 215_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -5)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -5, fixedPtDelta: -5.0))
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 217_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -3)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -3, fixedPtDelta: -3.0))
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 219_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -2)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -2, fixedPtDelta: -2.0))
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 221_000_000, senderID: 0, sourceProcessID: optionsPlusPID, isContinuous: true, scrollPhase: 2, pointAxis2: -2)),
            .passThrough(.hidCorrelationGestureBudgetExhausted)
        )

        // Direct/synthetic overlap anti-double-zoom: a direct hardware event arriving within 50ms
        // of an emitted Options+ synthetic event MUST fail open so one roll never zooms twice!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 224_000_000,
                senderID: 0x10003C2B0,
                isContinuous: false,
                lineAxis2: -1
            )),
            .passThrough(.directSyntheticOverlap)
        )

        // Opposite-sign scroll during active gesture MUST fail open!
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 226_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .changed
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 228_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 5
            )),
            .passThrough(.hidCorrelationSignMismatch)
        )

        // Rapid hardware reversal (-6, changed) -> positive Options+ CGEvent (+6) matches immediately!
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 230_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: -6,
            state: .changed
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 236_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 6, fixedPtDelta: 6.0))
        )

        // Gesture ends (.ended): unrelated same-direction continuous scroll during drain window fails open;
        // legitimate Options+ phase=4 frame passes AND immediately closes the drain window!
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 250_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 0,
            state: .ended
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 260_000_000,
                senderID: 0,
                sourceProcessID: unrelatedAppPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 2
            )),
            .passThrough(.hidCorrelationSourceProcessMismatch)
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 270_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 4,
                pointAxis2: 2
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 2, fixedPtDelta: 2.0))
        )
        // Drain window is now closed immediately after phase=4 even if within 65 ms!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 275_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 2
            )),
            .passThrough(.hidCorrelationGestureBudgetExhausted)
        )

        // Slot link-down invalidation immediately clears active gesture state.
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 400_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: -4,
            state: .began
        ))
        engine.invalidateHIDPPSlot(registryEntryID: boltDevice.registryEntryID, deviceIndex: 1)
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 405_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 4
            )),
            .passThrough(.hidCorrelationNoMatch)
        )

        // Direct-first followed by synthetic within 50ms ALSO rejects synthetic (no double zoom).
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 600_000_000,
                senderID: 0x10003C2B0,
                isContinuous: false,
                lineAxis2: 2
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: 2, fixedPtDelta: 2.0))
        )
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 605_000_000,
            registryEntryID: boltDevice.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: -4,
            state: .began
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 610_000_000,
                senderID: 0,
                sourceProcessID: optionsPlusPID,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 4
            )),
            .passThrough(.directSyntheticOverlap)
        )
    }

    func testAdversarialOptionsPlusOtherSyntheticConcurrentAndDuplicateReceivers() {
        let boltA = DeviceFingerprint(
            registryEntryID: 0x10003C294,
            senderRegistryIDs: [0x10003C294, 0x10003C2B0],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x02100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let boltB = DeviceFingerprint(
            registryEntryID: 0x10003D100,
            senderRegistryIDs: [0x10003D100, 0x10003D120],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x03100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )

        // 1. Calibration refuses Options+ HID++ correlation when duplicate receivers exist.
        var dupAcc = CalibrationAccumulator(
            targetDevice: boltA,
            hasDuplicateVendorProductDevices: true
        )
        let sample = HIDPPThumbWheelSample(
            timestampNs: 100_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 5,
            state: .began
        )
        dupAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 105_000_000, senderID: 0, isContinuous: true, scrollPhase: 1, pointAxis2: 5),
            recentHIDSamples: [],
            recentHIDPPSamples: [sample]
        )
        dupAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 115_000_000, senderID: 0, isContinuous: true, scrollPhase: 2, pointAxis2: 5),
            recentHIDSamples: [],
            recentHIDPPSamples: [sample]
        )
        XCTAssertNil(dupAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 120_000_000))

        // Setup active Options+ HID++ 0x2150 engine on boltA.
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        engine.registerDevice(boltA)
        engine.registerDevice(otherMouse)
        engine.applyCalibration(SelectedDeviceCalibration(
            registryEntryID: boltA.registryEntryID,
            senderRegistryIDs: boltA.senderRegistryIDs,
            localSelectionKey: boltA.localSelectionKey,
            vendorID: boltA.vendorID,
            productID: boltA.productID,
            locationID: boltA.locationID,
            displayName: boltA.displayName,
            transport: boltA.transport,
            attributionMode: .hidppThumbWheelCorrelation,
            hidToEventSign: 1,
            hidppDeviceIndex: 1,
            hidppFeatureIndex: 0x0E,
            verifiedDriverPID: 43504,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: 1
        ))

        // 2. Unrelated discrete sender-0 synthetic scroll source MUST fail open.
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 500_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .began
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 505_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: false,
                lineAxis2: 3
            )),
            .passThrough(.hidCorrelationNonContinuousSynthetic)
        )

        // 3. Concurrent same-device vertical wheel activity MUST fail open.
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 600_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vertical,
            rawDelta: 1
        ))
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 602_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .changed
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 605_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.hidCorrelationConcurrentVerticalActivity)
        )

        // 4. Concurrent activity from another mouse MUST fail open.
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 900_000_000,
            registryEntryID: otherMouse.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 905_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .changed
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 910_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.hidCorrelationAmbiguousConcurrentDevice)
        )

        // 5. Plugging in a second identical Bolt receiver MUST fail open immediately.
        engine.registerDevice(boltB)
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 1_500_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .changed
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 1_505_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.duplicateReceiverAmbiguous)
        )

        // 6. Auto-rebind MUST refuse Options+ HID++ correlation when duplicate receivers exist.
        engine.invalidate(reason: .systemWake)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 1_600_000_000, verifiedDriverPID: 43504))
        XCTAssertFalse(engine.operationalState.isActive)

        // 7. Empty verified agent discovery during calibration MUST fail open (never accept arbitrary PID).
        var emptyDiscoveryAcc = CalibrationAccumulator(targetDevice: boltA, verifiedDriverPIDs: [])
        emptyDiscoveryAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 2_000_000_000, senderID: 0, sourceProcessID: 43504, isContinuous: true, scrollPhase: 1, pointAxis2: 5),
            recentHIDSamples: [],
            recentHIDPPSamples: [HIDPPThumbWheelSample(timestampNs: 1_995_000_000, registryEntryID: boltA.registryEntryID, deviceIndex: 1, featureIndex: 0x0E, delta: 5, state: .began)]
        )
        emptyDiscoveryAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 2_010_000_000, senderID: 0, sourceProcessID: 43504, isContinuous: true, scrollPhase: 2, pointAxis2: 5),
            recentHIDSamples: [],
            recentHIDPPSamples: [HIDPPThumbWheelSample(timestampNs: 2_005_000_000, registryEntryID: boltA.registryEntryID, deviceIndex: 1, featureIndex: 0x0E, delta: 5, state: .changed)]
        )
        XCTAssertEqual(emptyDiscoveryAcc.hidppThumbWheelMatches, 0)
        XCTAssertNil(emptyDiscoveryAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 2_020_000_000))

        // 8. Auto-rebind MUST NOT fall back to a stale saved PID when live verifiedDriverPID is nil,
        //    and after driver restart (new PID 55000), old PID 43504 fails open while new PID succeeds.
        engine.unregisterDevice(registryEntryID: boltB.registryEntryID)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 2_100_000_000, verifiedDriverPID: nil))
        XCTAssertFalse(engine.operationalState.isActive)

        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 2_200_000_000, verifiedDriverPID: 55000))
        XCTAssertTrue(engine.operationalState.isActive)
        engine.recordHIDPPThumbWheelSample(HIDPPThumbWheelSample(
            timestampNs: 2_210_000_000,
            registryEntryID: boltA.registryEntryID,
            deviceIndex: 1,
            featureIndex: 0x0E,
            delta: 4,
            state: .began
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 2_215_000_000, senderID: 0, sourceProcessID: 43504, isContinuous: true, scrollPhase: 1, pointAxis2: 5)),
            .passThrough(.hidCorrelationSourceProcessMismatch)
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 2_218_000_000, senderID: 0, sourceProcessID: 55000, isContinuous: true, scrollPhase: 1, pointAxis2: 5)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 5, fixedPtDelta: 5.0))
        )
    }

    func testSleepAndSessionInactiveSuspensionPreventsPrematureRebindUntilActive() {
        let bolt = DeviceFingerprint(
            registryEntryID: 0x10002AB48,
            senderRegistryIDs: [0x10002AB48, 0x10002AB5A],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true, postDestination: .session),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: false)
        )
        engine.registerDevice(bolt)
        engine.applyCalibration(SelectedDeviceCalibration(
            registryEntryID: bolt.registryEntryID,
            senderRegistryIDs: bolt.senderRegistryIDs,
            localSelectionKey: bolt.localSelectionKey,
            vendorID: bolt.vendorID,
            productID: bolt.productID,
            locationID: bolt.locationID,
            displayName: bolt.displayName,
            transport: bolt.transport,
            attributionMode: .directSenderID,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: 1,
            postDestination: .session,
            osVersionString: "Version 27.2.1 (Build 26B131)"
        ))
        XCTAssertEqual(engine.operationalState, .active)

        // Sleep suspends engine; periodic recovery / tryAutoRebind MUST NOT re-arm while asleep!
        engine.invalidate(reason: .systemSleep)
        XCTAssertTrue(engine.isSuspended)
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 50, currentOSVersion: "Version 27.2.1 (Build 26B131)"))
        XCTAssertFalse(engine.operationalState.isActive)

        // Session resigns active while asleep -> waking alone MUST stay suspended until sessionActive!
        engine.invalidate(reason: .sessionInactive)
        engine.invalidate(reason: .systemWake)
        XCTAssertTrue(engine.isSuspended)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 80, currentOSVersion: "Version 27.2.1 (Build 26B131)"))

        // Session becomes active -> no longer suspended; rebinds cleanly without device-list change!
        engine.invalidate(reason: .sessionActive)
        XCTAssertFalse(engine.isSuspended)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 100, currentOSVersion: "Version 27.2.1 (Build 26B131)"))
        XCTAssertEqual(engine.operationalState, .active)

        // OS version change MUST refuse automatic rebind (requires fresh attended visual verification).
        engine.invalidate(reason: .systemWake)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 200, currentOSVersion: "Version 27.3.0 (Build 26C100)"))
        XCTAssertFalse(engine.operationalState.isActive)

        // Changing postDestination invalidates BOTH calibration and autoRebindCalibration.
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 250, currentOSVersion: "Version 27.2.1 (Build 26B131)"))
        var changedRoute = engine.preferences
        changedRoute.postDestination = .hid
        engine.updatePreferences(changedRoute)
        XCTAssertNil(engine.calibration)
        XCTAssertNil(engine.preferences.autoRebindCalibration)
        XCTAssertEqual(engine.operationalState, .disabled)
    }

    func testSafeAutoRebindAfterUSBReconnectAndRejectsAmbiguousDuplicateMouse() {
        let initialBolt = DeviceFingerprint(
            registryEntryID: 0x10002AB48,
            senderRegistryIDs: [0x10002AB48, 0x10002AB5A],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: false)
        )
        engine.registerDevice(initialBolt)
        engine.applyCalibration(SelectedDeviceCalibration(
            registryEntryID: initialBolt.registryEntryID,
            senderRegistryIDs: initialBolt.senderRegistryIDs,
            localSelectionKey: initialBolt.localSelectionKey,
            vendorID: initialBolt.vendorID,
            productID: initialBolt.productID,
            locationID: initialBolt.locationID,
            displayName: initialBolt.displayName,
            transport: initialBolt.transport,
            attributionMode: .directSenderID,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: 1
        ))
        XCTAssertEqual(engine.operationalState, .active)
        XCTAssertNotNil(engine.preferences.autoRebindCalibration)

        // Disconnect fails open immediately while keeping saved autoRebindCalibration.
        engine.unregisterDevice(registryEntryID: initialBolt.registryEntryID)
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.operationalState.isActive)
        XCTAssertNotNil(engine.preferences.autoRebindCalibration)

        // Reconnect with fresh IORegistry & DriverKit sender IDs -> auto-rebinds unambiguously.
        let reconnectedBolt = DeviceFingerprint(
            registryEntryID: 0x100039C9C,
            senderRegistryIDs: [0x100039C9C, 0x100039CB1],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        engine.registerDevice(reconnectedBolt)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 200))
        XCTAssertEqual(engine.operationalState, .active)
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 300, senderID: 0x100039CB1, lineAxis2: 1)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: 1, fixedPtDelta: 1.0))
        )
        // Old stale sender ID MUST NOT match after rebind.
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 310, senderID: 0x10002AB5A, lineAxis2: 1)),
            .passThrough(.unselectedOrUnknownSender)
        )

        // Ambiguous reconnect with two identical mice at different/unmatched locations MUST fail open.
        engine.unregisterDevice(registryEntryID: reconnectedBolt.registryEntryID)
        let dupA = DeviceFingerprint(
            registryEntryID: 0x100040001,
            senderRegistryIDs: [0x100040001, 0x100040002],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x02200000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let dupB = DeviceFingerprint(
            registryEntryID: 0x100040003,
            senderRegistryIDs: [0x100040003, 0x100040004],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x03300000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        engine.registerDevice(dupA)
        engine.registerDevice(dupB)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 500))
        XCTAssertFalse(engine.operationalState.isActive)
    }

    func testUSBReconnectWithFreshRegistryAndSenderIDsInvalidatesOldAndRecalibratesCleanly() {
        let initialBolt = DeviceFingerprint(
            registryEntryID: 0x10002AB48,
            senderRegistryIDs: [0x10002AB48, 0x10002AB5A],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: false)
        )
        engine.registerDevice(initialBolt)
        engine.applyCalibration(SelectedDeviceCalibration(
            registryEntryID: initialBolt.registryEntryID,
            senderRegistryIDs: initialBolt.senderRegistryIDs,
            localSelectionKey: initialBolt.localSelectionKey,
            vendorID: initialBolt.vendorID,
            productID: initialBolt.productID,
            locationID: initialBolt.locationID,
            displayName: initialBolt.displayName,
            transport: initialBolt.transport,
            attributionMode: .directSenderID,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: 1
        ))
        XCTAssertEqual(engine.operationalState, .active)

        // Disconnect removes old registryEntryID and fails open immediately.
        engine.unregisterDevice(registryEntryID: initialBolt.registryEntryID)
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.operationalState.isActive)

        // Reconnect assigns brand-new IORegistry & DriverKit sender IDs.
        let reconnectedBolt = DeviceFingerprint(
            registryEntryID: 0x100039C9C,
            senderRegistryIDs: [0x100039C9C, 0x100039CB1],
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        engine.registerDevice(reconnectedBolt)
        // Must NOT auto-intercept before re-calibration.
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 100, senderID: 0x100039CB1, lineAxis2: 1)),
            .passThrough(.inactiveState)
        )

        var acc = CalibrationAccumulator(targetDevice: reconnectedBolt)
        acc.observe(scroll: ScrollEventSnapshot(timestampNs: 200, senderID: 0x100039CB1, lineAxis2: 1), recentHIDSamples: [])
        acc.observe(scroll: ScrollEventSnapshot(timestampNs: 300, senderID: 0x100039CB1, lineAxis2: -1), recentHIDSamples: [])
        guard let newCal = acc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 400) else {
            return XCTFail("Expected clean recalibration after USB reconnect")
        }
        engine.applyCalibration(newCal)
        XCTAssertEqual(engine.operationalState, .active)
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(timestampNs: 500, senderID: 0x100039CB1, lineAxis2: 1)),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: 1, fixedPtDelta: 1.0))
        )
    }

    func testCalibrationAccumulatorSelectsDirectOrBoundedHIDAndRejectsAmbiguity() {
        var directAcc = CalibrationAccumulator(targetDevice: mx4Bluetooth)
        directAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 10_000_000, senderID: mx4Bluetooth.registryEntryID, lineAxis2: 1),
            recentHIDSamples: []
        )
        directAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 20_000_000, senderID: mx4Bluetooth.registryEntryID, lineAxis2: -1),
            recentHIDSamples: []
        )
        let directCal = directAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 30_000_000)
        XCTAssertEqual(directCal?.attributionMode, .directSenderID)

        var hidAcc = CalibrationAccumulator(targetDevice: mx4Bluetooth)
        let sample1 = RawHIDWheelSample(timestampNs: 100_000_000, registryEntryID: mx4Bluetooth.registryEntryID, axis: .horizontal, rawDelta: 1)
        let sample2 = RawHIDWheelSample(timestampNs: 150_000_000, registryEntryID: mx4Bluetooth.registryEntryID, axis: .horizontal, rawDelta: -1)
        hidAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 105_000_000, senderID: 0, isContinuous: true, pointAxis2: -4),
            recentHIDSamples: [sample1]
        )
        hidAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 155_000_000, senderID: 0, isContinuous: true, pointAxis2: 4),
            recentHIDSamples: [sample1, sample2]
        )
        let hidCal = hidAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 160_000_000)
        XCTAssertEqual(hidCal?.attributionMode, .boundedHIDCorrelation)
        XCTAssertEqual(hidCal?.hidToEventSign, -1)

        // Ambiguous concurrent other mouse blocks calibration
        var ambigAcc = CalibrationAccumulator(targetDevice: mx4Bluetooth)
        let otherSample = RawHIDWheelSample(timestampNs: 102_000_000, registryEntryID: otherMouse.registryEntryID, axis: .horizontal, rawDelta: 1)
        ambigAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 105_000_000, senderID: 0, isContinuous: true, pointAxis2: 4),
            recentHIDSamples: [sample1, otherSample]
        )
        XCTAssertNil(ambigAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 160_000_000))
    }

    // MARK: - 5. Mandatory >= 10,000 mixed deterministic synthetic classification suite

    func testTwelveThousandMixedSyntheticClassificationsZeroUnintendedCaptures() {
        var rng = DeterministicRNG(seed: 0x5753_4545_2026_1222)
        var directEngine = makeActiveEngine(mode: .directSenderID, direction: .normal, sensitivity: 1.0)
        var hidEngine = makeActiveEngine(mode: .boundedHIDCorrelation, hidToEventSign: 1, direction: .normal, sensitivity: 1.0)

        let totalCases = 12_000
        var targetDirectCases = 0
        var targetHIDCases = 0
        var nonTargetCases = 0
        var recursiveAttempts = 0
        var timestampNs: UInt64 = 1_000_000_000

        for index in 0..<totalCases {
            timestampNs &+= UInt64(rng.nextInt(in: 1_000_000...40_000_000))
            let bucket = index % 12

            switch bucket {
            case 0:
                // Valid selected-device direct continuous horizontal event (both directions)
                targetDirectCases += 1
                let delta = rng.nextInt(in: 1...25) * (rng.nextInt(in: 0...1) == 0 ? 1 : -1)
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: true,
                    pointAxis2: Int64(delta)
                )
                let decision = directEngine.classify(snap)
                XCTAssertEqual(
                    decision,
                    .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: Int32(delta), fixedPtDelta: Double(delta)))
                )

            case 1:
                // Valid selected-device direct discrete horizontal event
                targetDirectCases += 1
                let delta = rng.nextInt(in: 1...5) * (rng.nextInt(in: 0...1) == 0 ? 1 : -1)
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: false,
                    lineAxis2: Int64(delta),
                    fixedPtAxis2: Double(delta)
                )
                let decision = directEngine.classify(snap)
                XCTAssertEqual(
                    decision,
                    .emitNativeZoom(NormalizedZoomDelta(isContinuous: false, primaryDelta: Int32(delta), fixedPtDelta: Double(delta)))
                )

            case 2:
                // Self-generated WheelSee zoom output re-encountered by tap -> MUST never recurse
                recursiveAttempts += 1
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    eventTypeField55: 22,
                    userData: WheelSeeEventConstants.originMarker,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: true,
                    pointAxis2: 10
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.selfGeneratedOriginMarker))
                XCTAssertEqual(hidEngine.classify(snap), .passThrough(.selfGeneratedOriginMarker))

            case 3:
                // Native Zoom type 28 or Gesture type 29 -> MUST pass through
                nonTargetCases += 1
                let eventType = (index % 2 == 0) ? WheelSeeEventConstants.nativeZoomEventType : WheelSeeEventConstants.gestureEventType
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    eventTypeField55: eventType,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: true,
                    pointAxis2: 7
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.alreadyNativeZoomOrGestureEvent))
                XCTAssertEqual(hidEngine.classify(snap), .passThrough(.alreadyNativeZoomOrGestureEvent))

            case 4:
                // Vertical main wheel scroll on selected mouse -> MUST pass through
                nonTargetCases += 1
                let v = Int64(rng.nextInt(in: 1...10) * (rng.nextInt(in: 0...1) == 0 ? 1 : -1))
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    lineAxis1: v
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.verticalOrMixedAxis))

            case 5:
                // Mixed vertical + horizontal scroll -> MUST pass through
                nonTargetCases += 1
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: true,
                    pointAxis1: 2,
                    pointAxis2: 6
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.verticalOrMixedAxis))

            case 6:
                // Modifier held (Shift / Control / Option / Command) -> MUST pass through
                nonTargetCases += 1
                let mods: [ModifierFlags] = [.shift, .control, .option, .command]
                let mod = mods[rng.nextInt(in: 0...(mods.count - 1))]
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    modifiers: mod,
                    lineAxis2: 3
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.modifierKeyHeld))

            case 7:
                // Trackpad gesture phase or momentum phase -> MUST pass through
                nonTargetCases += 1
                let useMomentum = (rng.nextInt(in: 0...1) == 1)
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: mx4Bluetooth.registryEntryID,
                    isContinuous: true,
                    scrollPhase: useMomentum ? 0 : 2,
                    momentumPhase: useMomentum ? 2 : 0,
                    pointAxis2: 8
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.trackpadOrMomentumPhase))

            case 8:
                // Other mouse horizontal wheel -> MUST pass through
                nonTargetCases += 1
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: otherMouse.registryEntryID,
                    isContinuous: true,
                    pointAxis2: 9
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.unselectedOrUnknownSender))
                XCTAssertEqual(hidEngine.classify(snap), .passThrough(.unselectedOrUnknownSender))

            case 9:
                // Unknown/stale senderID or stripped senderID on direct engine -> MUST pass through
                nonTargetCases += 1
                let staleOrZero: UInt64 = (rng.nextInt(in: 0...1) == 0) ? 0 : 0xDEAD_BEEF
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: staleOrZero,
                    sourceProcessID: 1234,
                    isContinuous: true,
                    pointAxis2: 5
                )
                XCTAssertEqual(directEngine.classify(snap), .passThrough(.unselectedOrUnknownSender))

            case 10:
                // Valid bounded HID correlation (fresh exclusive raw HID horizontal sample)
                targetHIDCases += 1
                let dir = rng.nextInt(in: 0...1) == 0 ? 1 : -1
                let mag = rng.nextInt(in: 1...15) * dir
                // Ensure silence window passed after any previous concurrent test
                timestampNs &+= 60_000_000
                hidEngine.recordRawHIDSample(RawHIDWheelSample(
                    timestampNs: timestampNs - 3_000_000,
                    registryEntryID: mx4Bluetooth.registryEntryID,
                    axis: .horizontal,
                    rawDelta: Int64(dir)
                ))
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: 0,
                    isContinuous: true,
                    pointAxis2: Int64(mag)
                )
                XCTAssertEqual(
                    hidEngine.classify(snap),
                    .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: Int32(mag), fixedPtDelta: Double(mag)))
                )

            default:
                // Ambiguous concurrent other-device HID activity -> MUST fail open
                nonTargetCases += 1
                hidEngine.recordRawHIDSample(RawHIDWheelSample(
                    timestampNs: timestampNs - 4_000_000,
                    registryEntryID: otherMouse.registryEntryID,
                    axis: .vertical,
                    rawDelta: 1
                ))
                hidEngine.recordRawHIDSample(RawHIDWheelSample(
                    timestampNs: timestampNs - 2_000_000,
                    registryEntryID: mx4Bluetooth.registryEntryID,
                    axis: .horizontal,
                    rawDelta: 1
                ))
                let snap = ScrollEventSnapshot(
                    timestampNs: timestampNs,
                    senderID: 0,
                    isContinuous: true,
                    pointAxis2: 4
                )
                XCTAssertEqual(hidEngine.classify(snap), .passThrough(.hidCorrelationAmbiguousConcurrentDevice))
            }
        }

        XCTAssertEqual(totalCases, 12_000)
        XCTAssertEqual(targetDirectCases, 2_000)
        XCTAssertEqual(targetHIDCases, 1_000)
        XCTAssertEqual(recursiveAttempts, 1_000)
        XCTAssertEqual(nonTargetCases, 8_000)
        XCTAssertEqual(directEngine.counters.emittedZoom, UInt64(targetDirectCases))
        XCTAssertEqual(hidEngine.counters.emittedZoom, UInt64(targetHIDCases))
        XCTAssertEqual(directEngine.counters.selfEventsIgnored, UInt64(recursiveAttempts))
        XCTAssertEqual(hidEngine.counters.selfEventsIgnored, UInt64(recursiveAttempts))
    }

    func testLatencyHistogramPercentiles() {
        var hist = LatencyHistogram(capacity: 100)
        for v in UInt64(1)...UInt64(100) {
            hist.record(durationNs: v * 1_000)
        }
        let s = hist.summary()
        XCTAssertEqual(s.sampleCount, 100)
        XCTAssertEqual(s.totalRecorded, 100)
        XCTAssertTrue(s.p50Ns >= 50_000 && s.p50Ns <= 51_000)
        XCTAssertTrue(s.p95Ns >= 95_000 && s.p95Ns <= 96_000)
        XCTAssertEqual(s.maxNs, 100_000)
    }
}
