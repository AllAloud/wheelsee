import XCTest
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

        // Permission revocation fails open immediately
        engine = makeActiveEngine()
        engine.updatePermissions(PermissionSnapshot(accessibilityGranted: false, inputMonitoringGranted: true))
        if case .permissionRequired = engine.operationalState {
            // expected
        } else {
            XCTFail("Expected permissionRequired, got \(engine.operationalState)")
        }
        XCTAssertEqual(engine.classify(scroll), .passThrough(.inactiveState))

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

    func testLogiOptionsPlusBoundedVendorReportCorrelationIsExperimentalAndFailsOpenByDefault() {
        // Real Logi Options+ behavior observed on MX Master 4 over Logi Bolt:
        // Options+ diverts thumbwheel to sibling vendor HID interface (usagePage 0xFF00)
        // and posts synthetic continuous horizontal scrolls with senderID == 0 and phase 1/2/4.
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

        let vendorSample = RawHIDWheelSample(
            timestampNs: 100_000_000,
            registryEntryID: boltDevice.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        )

        // 1. DEFAULT (experimental OFF): MUST fail open during calibration and never accept vendorReport!
        var defaultAcc = CalibrationAccumulator(targetDevice: boltDevice)
        defaultAcc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 109_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 1,
                momentumPhase: 0,
                pointAxis2: -4
            ),
            recentHIDSamples: [vendorSample]
        )
        defaultAcc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 125_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: -5
            ),
            recentHIDSamples: [vendorSample]
        )
        XCTAssertEqual(defaultAcc.vendorReportMatches, 0)
        XCTAssertEqual(defaultAcc.ambiguousEvents, 2)
        XCTAssertNil(defaultAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 140_000_000))

        // 2. EXPLICIT EXPERIMENTAL OPT-IN: allows calibration when unambiguous.
        var acc = CalibrationAccumulator(
            targetDevice: boltDevice,
            allowExperimentalVendorCorrelation: true
        )
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 109_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 1,
                momentumPhase: 0,
                pointAxis2: -4
            ),
            recentHIDSamples: [vendorSample]
        )
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 125_000_000,
                senderID: 0,
                sourceProcessID: 43504,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: -5
            ),
            recentHIDSamples: [vendorSample]
        )
        // Trackpad swipe during calibration (senderID != 0, phase=2) must NOT pollute calibration.
        acc.observe(
            scroll: ScrollEventSnapshot(
                timestampNs: 130_000_000,
                senderID: 0x100033FCD,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: 3
            ),
            recentHIDSamples: [vendorSample]
        )

        guard let cal = acc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 140_000_000) else {
            return XCTFail("Expected experimental boundedVendorReportCorrelation calibration for Options+ Bolt")
        }
        XCTAssertEqual(cal.attributionMode, .boundedVendorReportCorrelation)
        XCTAssertTrue(cal.attributionMode.isExperimental)

        // Even if a saved experimental calibration exists, engine with experimental OFF MUST fail open!
        var defaultEngine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true, allowExperimentalVendorCorrelation: false),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        defaultEngine.registerDevice(boltDevice)
        defaultEngine.applyCalibration(cal)
        defaultEngine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 200_000_000,
            registryEntryID: boltDevice.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            defaultEngine.classify(ScrollEventSnapshot(
                timestampNs: 210_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 0,
                momentumPhase: 0,
                pointAxis2: -4
            )),
            .passThrough(.experimentalRouteDisabled)
        )

        // With explicit experimental opt-in enabled:
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true, allowExperimentalVendorCorrelation: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        engine.registerDevice(boltDevice)
        engine.applyCalibration(cal)
        XCTAssertEqual(engine.operationalState, .active)

        // Fresh vendor report (< 150 ms) + synthetic Options+ phase 1/2/4 -> emits smooth zoom!
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 200_000_000,
            registryEntryID: boltDevice.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 210_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 1,
                momentumPhase: 0,
                pointAxis2: -4
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -4, fixedPtDelta: -4.0))
        )
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 226_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: -9
            )),
            .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: -9, fixedPtDelta: -9.0))
        )

        // Trackpad horizontal swipe (senderID != 0) MUST ALWAYS pass through even within 150 ms!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 230_000_000,
                senderID: 0x100033FCD,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: 6
            )),
            .passThrough(.trackpadOrMomentumPhase)
        )

        // Main vertical wheel under Options+ (senderID == 0, pointAxis1 != 0) MUST pass through!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 232_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 0,
                momentumPhase: 0,
                pointAxis1: 13
            )),
            .passThrough(.verticalOrMixedAxis)
        )

        // Stale vendor report (> 150 ms) MUST fail open!
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 400_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 2,
                momentumPhase: 0,
                pointAxis2: -5
            )),
            .passThrough(.hidCorrelationNoMatch)
        )
    }

    func testAdversarialOptionsPlusUnrelatedVendorOtherSyntheticConcurrentAndDuplicateReceivers() {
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

        // 1. Calibration MUST refuse experimental vendor correlation when duplicate receivers exist.
        var dupAcc = CalibrationAccumulator(
            targetDevice: boltA,
            allowExperimentalVendorCorrelation: true,
            hasDuplicateVendorProductDevices: true
        )
        let vendorSample = RawHIDWheelSample(
            timestampNs: 100_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        )
        dupAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 105_000_000, senderID: 0, isContinuous: true, scrollPhase: 1, pointAxis2: 5),
            recentHIDSamples: [vendorSample]
        )
        dupAcc.observe(
            scroll: ScrollEventSnapshot(timestampNs: 115_000_000, senderID: 0, isContinuous: true, scrollPhase: 2, pointAxis2: 5),
            recentHIDSamples: [vendorSample]
        )
        XCTAssertNil(dupAcc.buildProposedCalibration(nativeZoomVerified: true, nowUptimeNs: 120_000_000))

        // Setup active experimental engine on boltA.
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true, allowExperimentalVendorCorrelation: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true, inputMonitoringRequired: true)
        )
        engine.registerDevice(boltA)
        engine.registerDevice(otherMouse)
        let expCal = SelectedDeviceCalibration(
            registryEntryID: boltA.registryEntryID,
            senderRegistryIDs: boltA.senderRegistryIDs,
            localSelectionKey: boltA.localSelectionKey,
            vendorID: boltA.vendorID,
            productID: boltA.productID,
            locationID: boltA.locationID,
            displayName: boltA.displayName,
            transport: boltA.transport,
            attributionMode: .boundedVendorReportCorrelation,
            nativeZoomVerified: true,
            calibratedAtUptimeNs: 1
        )
        engine.applyCalibration(expCal)

        // 2. Unrelated discrete sender-0 synthetic scroll source (e.g., line-mode automation tool)
        //    arriving right after a vendor report MUST fail open.
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 500_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 505_000_000,
                senderID: 0,
                sourceProcessID: 99999,
                isContinuous: false,
                lineAxis2: 3
            )),
            .passThrough(.hidCorrelationNonContinuousSynthetic)
        )

        // 3. Unrelated vendor activity coinciding with same-device raw HID vertical wheel activity
        //    MUST fail open even for a continuous sender-0 horizontal scroll.
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 600_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vertical,
            rawDelta: 1
        ))
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 602_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 605_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.hidCorrelationConcurrentVerticalActivity)
        )

        // 4. Concurrent activity from another mouse within the vendor window MUST fail open.
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 900_000_000,
            registryEntryID: otherMouse.registryEntryID,
            axis: .horizontal,
            rawDelta: 1
        ))
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 905_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 910_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.hidCorrelationAmbiguousConcurrentDevice)
        )

        // 5. Plugging in a second identical Bolt receiver (duplicate VID/PID) MUST immediately
        //    make experimental vendor correlation fail open.
        engine.registerDevice(boltB)
        engine.recordRawHIDSample(RawHIDWheelSample(
            timestampNs: 1_500_000_000,
            registryEntryID: boltA.registryEntryID,
            axis: .vendorReport,
            rawDelta: 1
        ))
        XCTAssertEqual(
            engine.classify(ScrollEventSnapshot(
                timestampNs: 1_505_000_000,
                senderID: 0,
                isContinuous: true,
                scrollPhase: 2,
                pointAxis2: 6
            )),
            .passThrough(.duplicateReceiverAmbiguous)
        )

        // 6. Auto-rebind MUST refuse experimental vendor correlation when duplicate receivers exist.
        engine.invalidate(reason: .systemWake)
        XCTAssertFalse(engine.tryAutoRebind(nowUptimeNs: 1_600_000_000))
        XCTAssertFalse(engine.operationalState.isActive)

        // 7. Turning OFF allowExperimentalVendorCorrelation clears experimental calibration and fails open.
        engine.unregisterDevice(registryEntryID: boltB.registryEntryID)
        XCTAssertTrue(engine.tryAutoRebind(nowUptimeNs: 1_700_000_000))
        XCTAssertTrue(engine.operationalState.isActive)
        var prefs = engine.preferences
        prefs.allowExperimentalVendorCorrelation = false
        engine.updatePreferences(prefs)
        XCTAssertNil(engine.calibration)
        XCTAssertNil(engine.preferences.autoRebindCalibration)
        XCTAssertEqual(engine.operationalState, .disabled)
    }

    func testSleepWakeWithoutDeviceListChangeAndNativeRouteOrOSChangeInvalidation() {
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

        // Sleep clears calibration and fails open immediately.
        engine.invalidate(reason: .systemSleep)
        XCTAssertNil(engine.calibration)
        XCTAssertFalse(engine.operationalState.isActive)

        // Wake without any device-list change can safely rebind when OS and route match.
        engine.invalidate(reason: .systemWake)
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
