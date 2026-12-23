import CoreGraphics
import CWheelSeeSPI
import XCTest
@testable import WheelSeeCore
@testable import WheelSeeMacOS

final class WheelSeeMacOSTests: XCTestCase {
    func testNativeZoomEventConstructionAndField55ReadbackInMemory() {
        XCTAssertTrue(ws_spi_zoom_field_self_check())
        XCTAssertTrue(NativeZoomAdapter.performInMemorySelfCheck())

        let adapter = NativeZoomAdapter(postLocation: .session)
        let delta = NormalizedZoomDelta(isContinuous: true, primaryDelta: 5, fixedPtDelta: 5.0)
        let (maybeEvent, status) = adapter.constructEvent(for: delta)
        XCTAssertEqual(status, WSZoomConstructOK)
        guard let event = maybeEvent else {
            XCTFail("Expected non-nil CGEvent from native zoom constructor")
            return
        }

        // Verify field 55 == 28, origin marker matches, zero modifiers, zero horizontal axis.
        XCTAssertEqual(ws_cgevent_get_raw_event_type(event), WheelSeeEventConstants.nativeZoomEventType)
        XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), WheelSeeEventConstants.originMarker)
        XCTAssertEqual(event.flags.rawValue, 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventScrollPhase), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventMomentumPhase), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), 5)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), 0)

        // Verify our classifier immediately ignores its own constructed event (zero recursion).
        let snap = ScrollEventTap.snapshotEvent(event, timestampNs: 1_000_000)
        var engine = ZoomClassifierEngine(
            preferences: WheelSeePreferences(isEnabled: true),
            permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true)
        )
        XCTAssertEqual(engine.classify(snap), .passThrough(.selfGeneratedOriginMarker))
    }

    func testZeroDeltaRejectedWithoutCreatingEvent() {
        let adapter = NativeZoomAdapter(postLocation: .session)
        let zero = NormalizedZoomDelta(isContinuous: true, primaryDelta: 0, fixedPtDelta: 0.0)
        let (event, status) = adapter.constructEvent(for: zero)
        XCTAssertNil(event)
        XCTAssertEqual(status, WSZoomConstructZeroDelta)
    }

    func testPreferencesStoreRoundTripAndClamping() {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("wheelsee-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("preferences.json")
        let store = PreferencesStore(fileURL: fileURL)

        // Missing file loads safe disabled defaults.
        let defaults = store.load()
        XCTAssertFalse(defaults.isEnabled)
        XCTAssertEqual(defaults.direction, .normal)
        XCTAssertEqual(defaults.sensitivity, 1.0)

        let savedPrefs = WheelSeePreferences(
            isEnabled: false,
            direction: .inverted,
            sensitivity: 2.25,
            launchAtLogin: false,
            selectedDeviceKey: "1133:45108:bluetooth:65537",
            selectedDeviceDisplayName: "MX Master 4 (Bluetooth)"
        )
        XCTAssertTrue(store.save(savedPrefs))
        let reloaded = store.load()
        XCTAssertEqual(reloaded, savedPrefs)

        // Verify postDestination persistence (.hid) and backward compatibility when field is absent.
        var hidPrefs = savedPrefs
        hidPrefs.postDestination = .hid
        XCTAssertTrue(store.save(hidPrefs))
        XCTAssertEqual(store.load().postDestination, .hid)

        let legacyJSON = """
        {"direction":"normal","isEnabled":false,"launchAtLogin":false,"sensitivity":1.5}
        """
        try? legacyJSON.data(using: .utf8)?.write(to: fileURL)
        let decodedLegacy = store.load()
        XCTAssertEqual(decodedLegacy.postDestination, .session)
        XCTAssertEqual(decodedLegacy.sensitivity, 1.5, accuracy: 1e-9)
    }

    func testDiscreteAndNegativeNativeZoomEventConstruction() {
        let adapter = NativeZoomAdapter(postLocation: .hid)
        XCTAssertEqual(adapter.postLocation.destination, .hid)
        let delta = NormalizedZoomDelta(isContinuous: false, primaryDelta: -3, fixedPtDelta: -3.0)
        let (maybeEvent, status) = adapter.constructEvent(for: delta)
        XCTAssertEqual(status, WSZoomConstructOK)
        guard let event = maybeEvent else {
            XCTFail("Expected non-nil discrete zoom event")
            return
        }
        XCTAssertEqual(ws_cgevent_get_raw_event_type(event), WheelSeeEventConstants.nativeZoomEventType)
        XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), WheelSeeEventConstants.originMarker)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventIsContinuous), 0)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis1), -3)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventDeltaAxis2), 0)
        XCTAssertEqual(event.flags.rawValue, 0)
    }

    func testVendorReportTargetResolutionRejectsDuplicateAmbiguousReceivers() {
        let boltA = DeviceFingerprint(
            registryEntryID: 0x1001,
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x01100000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let boltB = DeviceFingerprint(
            registryEntryID: 0x1002,
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0x02200000,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let boltNoLocA = DeviceFingerprint(
            registryEntryID: 0x2001,
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )
        let boltNoLocB = DeviceFingerprint(
            registryEntryID: 0x2002,
            vendorID: 0x046D,
            productID: 0xC548,
            locationID: 0,
            productName: "USB Receiver",
            manufacturer: "Logitech",
            transportRaw: "USB",
            supportsHorizontalWheel: true
        )

        // Single receiver with matching location resolves cleanly.
        XCTAssertEqual(
            HIDDeviceMonitor.resolveUniqueVendorReportTarget(
                devices: [boltA],
                vendorID: 0x046D,
                productID: 0xC548,
                locationID: 0x01100000
            ),
            0x1001
        )
        // Single receiver with mismatched non-zero location fails open.
        XCTAssertNil(
            HIDDeviceMonitor.resolveUniqueVendorReportTarget(
                devices: [boltA],
                vendorID: 0x046D,
                productID: 0xC548,
                locationID: 0x99999999
            )
        )
        // Duplicate receivers with locationID == 0 fail open (never pick first arbitrarily).
        XCTAssertNil(
            HIDDeviceMonitor.resolveUniqueVendorReportTarget(
                devices: [boltA, boltB],
                vendorID: 0x046D,
                productID: 0xC548,
                locationID: 0
            )
        )
        XCTAssertNil(
            HIDDeviceMonitor.resolveUniqueVendorReportTarget(
                devices: [boltNoLocA, boltNoLocB],
                vendorID: 0x046D,
                productID: 0xC548,
                locationID: 0
            )
        )
        // Duplicate receivers with distinct non-zero locationID resolve only the unique match.
        XCTAssertEqual(
            HIDDeviceMonitor.resolveUniqueVendorReportTarget(
                devices: [boltA, boltB],
                vendorID: 0x046D,
                productID: 0xC548,
                locationID: 0x02200000
            ),
            0x1002
        )
    }

    func testScrollEventTapStopRacingWithStartAndStartTimeoutNeverLeaksTap() {
        // 1. Start timeout cancels in-flight tap creation cleanly.
        let timeoutTap = ScrollEventTap(
            mode: .listenOnly,
            classifyHandler: { _ in .passThrough(.inactiveState) },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        timeoutTap.preCreateDelayForTesting = 0.25
        let timedOutStarted = timeoutTap.start(timeoutSeconds: 0.05)
        XCTAssertFalse(timedOutStarted)
        XCTAssertFalse(timeoutTap.isRunning)
        // Wait past the simulated delay and verify the cancelled thread never activated the tap.
        Thread.sleep(forTimeInterval: 0.30)
        XCTAssertFalse(timeoutTap.isRunning)

        // 2. Concurrent stop() called while start() is in-flight (pre-create) cancels creation cleanly.
        let raceTap = ScrollEventTap(
            mode: .listenOnly,
            classifyHandler: { _ in .passThrough(.inactiveState) },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        raceTap.preCreateDelayForTesting = 0.15
        let exp = expectation(description: "start finishes after concurrent stop")
        let startResult = LockedBox(true)
        DispatchQueue.global(qos: .userInitiated).async {
            startResult.set(raceTap.start(timeoutSeconds: 2.0))
            exp.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.04)
        raceTap.stop()
        wait(for: [exp], timeout: 2.0)
        XCTAssertFalse(startResult.get())
        XCTAssertFalse(raceTap.isRunning)

        // 3. Concurrent stop() called AFTER resource creation (before CFRunLoopRun) cancels cleanly.
        let postCreateTap = ScrollEventTap(
            mode: .listenOnly,
            classifyHandler: { _ in .passThrough(.inactiveState) },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        postCreateTap.postCreateDelayForTesting = 0.15
        let postExp = expectation(description: "post-create start finishes after concurrent stop")
        let postResult = LockedBox(true)
        DispatchQueue.global(qos: .userInitiated).async {
            postResult.set(postCreateTap.start(timeoutSeconds: 2.0))
            postExp.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.04)
        postCreateTap.stop()
        wait(for: [postExp], timeout: 2.0)
        XCTAssertFalse(postResult.get())
        XCTAssertFalse(postCreateTap.isRunning)

        // 4. Stale generation callbacks MUST fail open and never invoke classifyHandler.
        let classifyInvoked = LockedBox(false)
        let staleTap = ScrollEventTap(
            mode: .active,
            classifyHandler: { _ in
                classifyInvoked.set(true)
                return .absorbSubUnitCarry
            },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        guard let syntheticScroll = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .pixel,
            wheelCount: 2,
            wheel1: 0,
            wheel2: 5,
            wheel3: 0
        ) else {
            return XCTFail("Failed to construct synthetic scroll CGEvent")
        }
        let returned = staleTap.handleTapEvent(
            generation: 0,
            proxy: nil,
            type: .scrollWheel,
            event: syntheticScroll
        )
        XCTAssertNotNil(returned)
        XCTAssertFalse(classifyInvoked.get())
        XCTAssertFalse(staleTap.isCurrentRunningGeneration(0))

        // 5. In-flight callback interrupted by stop() mid-classification MUST NOT emit or consume!
        let emitted = LockedBox(false)
        let inFlightTapBox = LockedBox<ScrollEventTap?>(nil)
        let inFlightTap = ScrollEventTap(
            mode: .active,
            classifyHandler: { _ in
                inFlightTapBox.get()?.stop()
                return .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 5, fixedPtDelta: 5.0))
            },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        inFlightTapBox.set(inFlightTap)
        inFlightTap.emitOverrideForTesting = { _ in
            emitted.set(true)
            return .ok
        }
        inFlightTap.forceRunningStateForTesting(generation: 7)
        let inFlightResult = inFlightTap.handleTapEvent(
            generation: 7,
            proxy: nil,
            type: .scrollWheel,
            event: syntheticScroll
        )
        XCTAssertNotNil(inFlightResult, "In-flight callback stopped mid-classification must pass event through untouched")
        XCTAssertFalse(emitted.get(), "Stopped generation must never emit a zoom event")
        XCTAssertFalse(inFlightTap.isRunning)
    }

    func testHIDDeviceMonitorStopRestartGenerationIsolation() {
        let monitor = HIDDeviceMonitor(
            onDevicesChanged: { _ in },
            onRawSample: { _ in },
            onHIDPPSample: { _ in },
            onHIDPPSlotLinkChanged: { _, _, _ in }
        )
        let gen0 = monitor.currentGenerationForTesting
        monitor.stop()
        let gen1 = monitor.currentGenerationForTesting
        XCTAssertGreaterThan(gen1, gen0)
        XCTAssertFalse(monitor.isLiveHIDMonitoring)

        // Rapid stop/restart cycles must advance generation cleanly and leave no live session after stop.
        _ = monitor.start()
        let gen2 = monitor.currentGenerationForTesting
        XCTAssertGreaterThan(gen2, gen1)
        monitor.stop()
        XCTAssertFalse(monitor.isLiveHIDMonitoring)
        let gen3 = monitor.currentGenerationForTesting
        XCTAssertGreaterThan(gen3, gen2)
    }
}
