import CoreGraphics
import CWheelSeeSPI
import XCTest
@testable import WheelSeeCore
@testable import WheelSeeMacOS

final class WheelSeeMacOSTests: XCTestCase {
    func testAttendedGeometryTrialCannotOutliveExactGenerationOrDeadline() throws {
        typealias Sampler = VerticalZoomGeometrySampler
        let sample = RawHIDWheelSample(timestampNs: 100_000_000, registryEntryID: 123,
                                      axis: .vertical, rawDelta: 6)
        let physical = CGPoint(x: 200, y: 200)
        let geometry = VerticalZoomGeometry(display: CGRect(x: 0, y: 0, width: 1000, height: 800),
                                            center: CGPoint(x: 500, y: 400), factor: 2)
        let witness = VerticalWindowWitness(windowID: 1, ownerPID: 2,
                                            bounds: CGRect(x: 0, y: 0, width: 1000, height: 800))
        func reading(_ ticket: Sampler.Ticket) -> Sampler.Reading {
            Sampler.Reading(sample: sample, generation: ticket.generation, sampledAt: 103_000_000,
                physical: physical, geometry: geometry, useWindowLocation: ticket.trial?.useWindowLocation ?? false,
                witness: ticket.trial?.useWindowLocation == true ? witness : nil, trial: ticket.trial)
        }
        var state = Sampler.State()
        state.beginTrial(deadline: 110_000_000, display: 1, deeper: true)
        let oldTicket = try XCTUnwrap(state.beginRequest(now: 100_000_000))
        let old = reading(oldTicket)
        // Expiration happens while an asynchronous trial request is outstanding.
        XCTAssertNil(state.beginRequest(now: 110_000_000))
        XCTAssertNil(state.trial)
        XCTAssertNotEqual(state.generation, oldTicket.generation)
        state.complete(oldTicket, reading: old, status: "old", invalidatedContext: false, now: 111_000_000)
        XCTAssertNil(state.reading)
        XCTAssertNil(state.consume(sample: sample, event: physical, now: 111_000_000))
        XCTAssertFalse(state.authorizes(old, now: 111_000_000))

        // Even if another trial with the same display/other fields is started,
        // its new generation cannot authorize a previously consumed reading.
        state.beginTrial(deadline: 120_000_000, display: 1, deeper: true)
        let currentTicket = try XCTUnwrap(state.beginRequest(now: 111_000_000))
        let current = reading(currentTicket)
        state.complete(currentTicket, reading: current, status: "current", invalidatedContext: false, now: 112_000_000)
        let selection = try XCTUnwrap(state.consume(sample: sample, event: physical, now: 113_000_000))
        XCTAssertEqual(selection.target, CGPoint(x: 350, y: 300))
        XCTAssertNotNil(selection.witness)
        XCTAssertTrue(state.authorizes(selection.authorization, now: 114_000_000))
        XCTAssertFalse(state.authorizes(old, now: 114_000_000))
        XCTAssertFalse(state.authorizes(selection.authorization, now: 120_000_000))
        XCTAssertNil(state.trial)

        // Context invalidation and late completion cannot re-arm a reading.
        state.beginTrial(deadline: 140_000_000, display: 1, deeper: true)
        let pending = try XCTUnwrap(state.beginRequest(now: 115_000_000))
        let pendingReading = reading(pending)
        state.invalidate(status: "context changed")
        state.complete(pending, reading: pendingReading, status: "stale", invalidatedContext: false, now: 116_000_000)
        XCTAssertNil(state.reading)
        XCTAssertFalse(state.authorizes(pendingReading, now: 116_000_000))

        // Baseline with known mode has a separate, nil-trial generation and
        // remains possible on the next matched fresh raw sample, not old trial.
        let ordinaryTicket = try XCTUnwrap(state.beginRequest(now: 117_000_000))
        let ordinary = reading(ordinaryTicket)
        state.complete(ordinaryTicket, reading: ordinary, status: "ordinary", invalidatedContext: false, now: 118_000_000)
        let ordinarySelection = try XCTUnwrap(state.consume(sample: sample, event: physical, now: 119_000_000))
        XCTAssertNil(ordinarySelection.witness)
        XCTAssertTrue(state.authorizes(ordinarySelection.authorization, now: 125_000_000))
        XCTAssertFalse(state.authorizes(ordinarySelection.authorization, now: 125_000_001))
        state.invalidate(status: "disabled")
        XCTAssertFalse(state.authorizes(ordinarySelection.authorization, now: 119_000_000))

        // An attested read cannot be accepted by a missing trial even if both
        // raw/geometry timestamps are fresh. The generation also participates.
        XCTAssertNil(current.target(sample: sample, event: physical, now: 112_000_000, currentTrial: nil))

        // Completion independently detects expiration without another request
        // or main-thread status poll. A result exactly at deadline is too late.
        state.beginTrial(deadline: 120_000_000, display: 1, deeper: true)
        let late = try XCTUnwrap(state.beginRequest(now: 119_000_000))
        state.complete(late, reading: reading(late), status: "late",
            invalidatedContext: false, now: 120_000_000)
        XCTAssertNil(state.trial)
        XCTAssertNil(state.reading)
        XCTAssertNotEqual(state.generation, late.generation)

        // Re-enrolling while the old queue is running, even with identical
        // deadline and display, never publishes the old trial result.
        state.beginTrial(deadline: 150_000_000, display: 1, deeper: true)
        let replaced = try XCTUnwrap(state.beginRequest(now: 118_000_000))
        state.beginTrial(deadline: 150_000_000, display: 1, deeper: true)
        XCTAssertNil(state.beginRequest(now: 119_000_000))
        state.complete(replaced, reading: reading(replaced), status: "old",
            invalidatedContext: false, now: 120_000_000)
        XCTAssertNil(state.reading)
        XCTAssertNotEqual(state.trial, replaced.trial)

        // A read that detects a changed context invalidates the attestation,
        // even if the callback happens before the five-minute deadline.
        let changed = try XCTUnwrap(state.beginRequest(now: 121_000_000))
        state.complete(changed, reading: reading(changed), status: "context",
            invalidatedContext: true, now: 122_000_000)
        XCTAssertNil(state.trial)
        XCTAssertNil(state.reading)
        XCTAssertFalse(state.authorizes(reading(changed), now: 123_000_000))
    }

    func testExperimentalWindowLocationCopyAndRecipientHold() throws {
        let witness = VerticalWindowWitness(windowID: 9001, ownerPID: 9002,
            bounds: CGRect(x: 360, y: 270, width: 500, height: 400))
        XCTAssertEqual(witness.correctedLocal(originalGlobal: CGPoint(x: 400, y: 300),
            originalLocal: CGPoint(x: 40, y: 30), targetGlobal: CGPoint(x: 460, y: 360)),
            CGPoint(x: 100, y: 90))
        XCTAssertEqual(witness.correctedLocal(originalGlobal: CGPoint(x: 400, y: 300),
            originalLocal: CGPoint(x: 40, y: 370), targetGlobal: CGPoint(x: 460, y: 360)),
            CGPoint(x: 100, y: 310))
        XCTAssertNil(witness.correctedLocal(originalGlobal: CGPoint(x: 400, y: 300),
            originalLocal: CGPoint(x: 40, y: 30), targetGlobal: CGPoint(x: 200, y: 200)))
        XCTAssertNil(witness.correctedLocal(originalGlobal: CGPoint(x: 400, y: 300),
            originalLocal: CGPoint(x: 5, y: 30), targetGlobal: CGPoint(x: 460, y: 360)))
        XCTAssertNil(witness.correctedLocal(originalGlobal: CGPoint(x: 400, y: 470),
            originalLocal: CGPoint(x: 40, y: 200), targetGlobal: CGPoint(x: 460, y: 360)))
        for phase: Int64 in [0, 1, 2, 4] {
            for delta: Int32 in [-10, 10] {
                let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                    wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0))
                event.location = CGPoint(x: 400, y: 300)
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                let originalLocal = CGPoint(x: 40, y: 30)
                guard ws_spi_set_window_location(event, originalLocal) else {
                    throw XCTSkip("Optional window-local SPI unavailable")
                }
                let snapshot = ScrollEventTap.snapshotEvent(event, timestampNs: 42)
                XCTAssertNil(ScrollEventTap.correctedVerticalWindowEvent(event, snapshot: snapshot,
                    target: CGPoint(x: 460, y: 360), witness: witness))
                let copy = try XCTUnwrap(event.copy())
                copy.location = CGPoint(x: 460, y: 360)
                XCTAssertTrue(ws_spi_set_window_location(copy, CGPoint(x: 100, y: 90)))
                var local = CGPoint.zero
                XCTAssertTrue(ws_spi_read_window_location(copy, &local))
                XCTAssertEqual(local, CGPoint(x: 100, y: 90))
                XCTAssertEqual(copy.location, CGPoint(x: 460, y: 360))
                XCTAssertTrue(ws_spi_read_window_location(event, &local))
                XCTAssertEqual(local, originalLocal)
                XCTAssertEqual(event.location, CGPoint(x: 400, y: 300))
                XCTAssertEqual(ScrollEventTap.snapshotEvent(event, timestampNs: 42), snapshot)
                XCTAssertEqual(copy.getIntegerValueField(.scrollWheelEventScrollPhase), phase)
                XCTAssertEqual(copy.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
                    event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
            }
        }
    }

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
        hidPrefs.verticalCompatibilityEnabled = true
        XCTAssertTrue(store.save(hidPrefs))
        XCTAssertEqual(store.load().postDestination, .hid)
        XCTAssertTrue(store.load().verticalCompatibilityEnabled)

        let legacyJSON = """
        {"direction":"normal","isEnabled":false,"launchAtLogin":false,"sensitivity":1.5}
        """
        try? legacyJSON.data(using: .utf8)?.write(to: fileURL)
        let decodedLegacy = store.load()
        XCTAssertEqual(decodedLegacy.postDestination, .session)
        XCTAssertFalse(decodedLegacy.verticalCompatibilityEnabled)
        XCTAssertEqual(decodedLegacy.sensitivity, 1.5, accuracy: 1e-9)
    }

    @MainActor
    func testCalibrationSurvivesPreferencesReloadAndControllerRelaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("wheelsee-profile-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PreferencesStore(fileURL: directory.appendingPathComponent("preferences.json"))
        let device = DeviceFingerprint(
            registryEntryID: 123, senderRegistryIDs: [321], vendorID: 0x046D, productID: 0xC548,
            locationID: 42, productName: "MX Master 4", manufacturer: "Logitech",
            transportRaw: "USB", supportsHorizontalWheel: true
        )
        for mode in [AttributionMode.directSenderID, .boundedHIDCorrelation, .hidppThumbWheelCorrelation] {
            let calibration = SelectedDeviceCalibration(
                registryEntryID: device.registryEntryID, senderRegistryIDs: device.senderRegistryIDs,
                localSelectionKey: device.localSelectionKey, vendorID: device.vendorID, productID: device.productID,
                locationID: device.locationID, displayName: device.displayName, transport: device.transport,
                attributionMode: mode, hidToEventSign: -1, hidppDeviceIndex: 1, hidppFeatureIndex: 19,
                verifiedDriverPID: 9876, nativeZoomVerified: true, calibratedAtUptimeNs: 1234567,
                postDestination: .session, osVersionString: NativeZoomAdapter.currentOSVersionString
            )
            let old = WheelSeePreferences(
                isEnabled: true, direction: .inverted, sensitivity: 2.5, selectedDeviceKey: device.localSelectionKey,
                selectedDeviceDisplayName: device.displayName, autoRebindCalibration: calibration
            )
            // Migrate previously written versions which still encoded live sender/registry IDs.
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(old).write(to: store.fileURL)
            let loaded = store.load()
            XCTAssertTrue(loaded.isEnabled)
            XCTAssertEqual(loaded.autoRebindCalibration, calibration.persistedProfile())
            XCTAssertEqual(loaded.autoRebindCalibration?.registryEntryID, 0)
            XCTAssertTrue(loaded.autoRebindCalibration?.senderRegistryIDs.isEmpty == true)
            XCTAssertNil(loaded.autoRebindCalibration?.verifiedDriverPID)
            XCTAssertEqual(loaded.autoRebindCalibration?.calibratedAtUptimeNs, 0)
            XCTAssertTrue(store.save(loaded))
            XCTAssertEqual(store.load(), loaded)
            let controller = WheelSeeController(preferencesStore: store, autoStart: false)
            // Availability/permission may be absent in hosted CI, but the saved
            // request survives and no stale live calibration authorizes interception.
            XCTAssertTrue(controller.preferences.isEnabled)
            XCTAssertNotNil(controller.preferences.autoRebindCalibration)
            XCTAssertNil(controller.activeCalibration)
            XCTAssertFalse(controller.operationalState.isActive)

            var disabled = loaded
            disabled.isEnabled = false
            XCTAssertTrue(store.save(disabled))
            XCTAssertFalse(WheelSeeController(preferencesStore: store, autoStart: false).preferences.isEnabled)
        }

        // A damaged calibration should not erase unrelated valid settings.
        let invalid = """
        {"direction":"inverted","isEnabled":true,"launchAtLogin":false,"sensitivity":2.5,"autoRebindCalibration":{"attributionMode":"unknown"}}
        """
        try Data(invalid.utf8).write(to: store.fileURL)
        let recovered = store.load()
        XCTAssertNil(recovered.autoRebindCalibration)
        XCTAssertEqual(recovered.direction, .inverted)
        XCTAssertEqual(recovered.sensitivity, 2.5)
    }

    func testEventSourceNeverSuppressesLocalInputAndPhaseCopyPreservesOriginal() throws {
        let adapter = NativeZoomAdapter()
        XCTAssertTrue(adapter.permitsLocalInputForTesting)
        let event = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
            wheel1: 0, wheel2: 12, wheel3: 0
        ))
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        event.flags = []
        let original = ScrollEventTap.snapshotEvent(event, timestampNs: 42)
        let input = ScrollEventSnapshot(timestampNs: 42, senderID: 0, isContinuous: true, scrollPhase: 2, pointAxis2: 12)
        let copy = try XCTUnwrap(ScrollEventTap.neutralizedHorizontalPhaseEvent(event, snapshot: input))
        let forwarded = ScrollEventTap.snapshotEvent(copy, timestampNs: 42)
        XCTAssertEqual(forwarded.scrollPhase, 2)
        XCTAssertEqual(forwarded.momentumPhase, 0)
        XCTAssertFalse(forwarded.hasNonZeroHorizontalAxis)
        XCTAssertEqual(ScrollEventTap.snapshotEvent(event, timestampNs: 42), original)
        XCTAssertNil(ScrollEventTap.neutralizedHorizontalPhaseEvent(event, snapshot: ScrollEventSnapshot(
            timestampNs: 42, senderID: 0, isContinuous: true, scrollPhase: 2, pointAxis1: 4, pointAxis2: 12
        )))

        // Even an injected bad classifier is unable to consume a vertical or mixed-axis event.
        let classified = LockedBox(false)
        let emitted = LockedBox(false)
        let tap = ScrollEventTap(
            classifyHandler: { _ in
                classified.set(true)
                return .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 12, fixedPtDelta: 12))
            }, tapDisabledHandler: { _ in false }, emitFailureHandler: { _ in }
        )
        tap.forceRunningStateForTesting(generation: 1)
        tap.emitOverrideForTesting = { _ in emitted.set(true); return .ok }
        let mixed = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
            wheel1: 7, wheel2: 3, wheel3: 0
        ))
        let result = try XCTUnwrap(tap.handleTapEvent(generation: 1, proxy: nil, type: .scrollWheel, event: mixed))
        XCTAssertTrue(result.takeUnretainedValue() === mixed)
        XCTAssertFalse(classified.get())
        XCTAssertFalse(emitted.get())
        tap.stop()
    }

    func testNativeSyntheticBackingWitnessOnlyReadsHIDPayload() throws {
        var counts = BackingScrollProbeCounts()
        // Native in-memory constructor only: never install a tap, post input,
        // construct a private HID event or mutate its backing object.
        for phase in [Int64(1), 2, 4] {
            for delta in [Int32(-9), 9] {
                let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                    wheelCount: 2, wheel1: 0, wheel2: delta, wheel3: 0))
                event.location = CGPoint(x: 80, y: 40)
                event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
                let before = ScrollEventTap.snapshotEvent(event, timestampNs: 42)
                XCTAssertTrue(before.hasNonZeroHorizontalAxis)
                let backingBefore = BackingScrollReading(event: event)
                let copy = try XCTUnwrap(ScrollEventTap.neutralizedHorizontalPhaseEvent(event, snapshot: before))
                let backingOriginalAfter = BackingScrollReading(event: event)
                let backingCopyAfter = BackingScrollReading(event: copy)
                let same = BackingScrollReading.sameBackingObject(original: event, copy: copy)
                counts.observe(before: backingBefore, originalAfter: backingOriginalAfter,
                               copyAfter: backingCopyAfter, sameObject: same)
                XCTAssertEqual(ScrollEventTap.snapshotEvent(event, timestampNs: 42), before)
                XCTAssertEqual(copy.timestamp, event.timestamp)
                XCTAssertEqual(copy.flags, event.flags)
                XCTAssertEqual(copy.location, event.location)
                XCTAssertEqual(copy.getIntegerValueField(.scrollWheelEventScrollPhase), phase)
                XCTAssertFalse(ScrollEventTap.snapshotEvent(copy, timestampNs: 42).hasNonZeroHorizontalAxis)
                XCTAssertFalse(ScrollEventTap.snapshotEvent(copy, timestampNs: 42).hasNonZeroVerticalOrTertiaryAxis)
            }
        }
        print("BACKING_WITNESS attempted=\(counts.attempted) readable=\(counts.readable) absent=\(counts.absent) unavailable=\(counts.unavailable) other_invalid=\(counts.otherTypeOrInvalid) retained_x=\(counts.retainedHorizontal) original_changed=\(counts.originalChanged) shared=\(counts.sharedObject) distinct=\(counts.distinctObject)")
        XCTAssertEqual(counts.attempted, 6)
        XCTAssertEqual(counts.readable + counts.absent + counts.unavailable + counts.otherTypeOrInvalid, 6)
        XCTAssertEqual(counts.originalChanged, 0, "A public-field copy must not modify original backing data")
        // A synthetic event with no backing is INCONCLUSIVE, never evidence
        // that actual hardware/driver events have zero backing or deep copies.
    }

    func testBackingWitnessCountsDistinguishUnknownAndNonzero() {
        var counts = BackingScrollProbeCounts()
        let original = BackingScrollReading(state: .readable, x: 2)
        counts.observe(before: original, originalAfter: original,
            copyAfter: BackingScrollReading(state: .readable, x: 2), sameObject: true)
        counts.observe(before: original, originalAfter: BackingScrollReading(state: .readable),
            copyAfter: BackingScrollReading(state: .readable), sameObject: false)
        counts.observe(before: BackingScrollReading(state: .absent), originalAfter: BackingScrollReading(state: .absent),
            copyAfter: BackingScrollReading(state: .absent), sameObject: nil)
        counts.observe(before: BackingScrollReading(state: .unavailable), originalAfter: BackingScrollReading(state: .unavailable),
            copyAfter: BackingScrollReading(state: .unavailable), sameObject: nil)
        XCTAssertEqual(counts.attempted, 4)
        XCTAssertEqual(counts.readable, 2)
        XCTAssertEqual(counts.retainedHorizontal, 1)
        XCTAssertEqual(counts.originalChanged, 1)
        XCTAssertEqual(counts.sharedObject, 1)
        XCTAssertEqual(counts.distinctObject, 1)
        XCTAssertEqual(counts.absent, 1)
        XCTAssertEqual(counts.unavailable, 1)
    }

    func testRunningExecutableGuardLatchesWhenReplacedAndNeverRearms() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("synthetic-executable")
        try Data([1, 2, 3]).write(to: url)
        let guardState = try XCTUnwrap(RunningExecutableGuard(url: url))
        XCTAssertTrue(guardState.isCurrent())
        let moved = dir.appendingPathComponent("old")
        try FileManager.default.moveItem(at: url, to: moved)
        XCTAssertFalse(guardState.isCurrent())
        try FileManager.default.moveItem(at: moved, to: url)
        XCTAssertFalse(guardState.isCurrent(), "old process never rearms on replacement")
        let current = try XCTUnwrap(RunningExecutableGuard(url: url))
        try Data([7, 8, 9, 10]).write(to: url, options: .atomic)
        XCTAssertFalse(current.isCurrent())
    }

    func testExperimentalVerticalLocationCopyOnlyChangesLocation() throws {
        let e = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                     wheel1: 9, wheel2: 0, wheel3: 0))
        e.location = CGPoint(x: 100, y: 200)
        e.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        let before = ScrollEventTap.snapshotEvent(e, timestampNs: 42)
        let target = CGPoint(x: 400, y: 200)
        let copy = try XCTUnwrap(ScrollEventTap.correctedVerticalLocationEvent(e, snapshot: before, target: target))
        XCTAssertFalse(copy === e)
        XCTAssertEqual(copy.location, target)
        XCTAssertEqual(e.location, CGPoint(x: 100, y: 200))
        XCTAssertEqual(ScrollEventTap.snapshotEvent(copy, timestampNs: 42), before)
        XCTAssertEqual(copy.timestamp, e.timestamp)
        XCTAssertEqual(copy.flags, e.flags)
        e.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        XCTAssertNil(ScrollEventTap.correctedVerticalLocationEvent(e,
            snapshot: ScrollEventTap.snapshotEvent(e, timestampNs: 42), target: target))
    }

    func testGeometryReadingRequiresExactFreshRawReport() {
        let sample = RawHIDWheelSample(timestampNs: 100_000_000, registryEntryID: 123,
                                      axis: .vertical, rawDelta: 6)
        let physical = CGPoint(x: 200, y: 200)
        let reading = VerticalZoomGeometrySampler.Reading(sample: sample, generation: 0, sampledAt: 103_000_000,
            physical: physical, geometry: VerticalZoomGeometry(
                display: CGRect(x: 0, y: 0, width: 1000, height: 800),
                center: CGPoint(x: 500, y: 400), factor: 2), useWindowLocation: false, witness: nil, trial: nil)
        XCTAssertEqual(reading.target(sample: sample, event: physical, now: 105_000_000), CGPoint(x: 350, y: 300))
        XCTAssertNil(reading.target(sample: sample, event: physical, now: 102_000_000), "late result")
        XCTAssertNil(reading.target(sample: sample, event: physical, now: 125_000_001), "stale raw sample")
        XCTAssertNil(reading.target(sample: sample, event: CGPoint(x: 350, y: 300), now: 105_000_000), "already logical")
        let other = RawHIDWheelSample(timestampNs: 100_000_000, registryEntryID: 456, axis: .vertical, rawDelta: 6)
        XCTAssertNil(reading.target(sample: other, event: physical, now: 105_000_000))
        let later = RawHIDWheelSample(timestampNs: 101_000_000, registryEntryID: 123, axis: .vertical, rawDelta: 6)
        XCTAssertNil(reading.target(sample: later, event: physical, now: 105_000_000))
    }

    func testLocationProbeBucketsRejectDelayedOrInvalidSamples() {
        var counts = VerticalLocationProbeCounts()
        counts.observe(dx: 1, dy: -1, sampleAgeNs: 1_000_000)
        counts.observe(dx: 20, dy: 0, sampleAgeNs: 5_000_000)
        counts.observe(dx: -120, dy: 2, sampleAgeNs: 10_000_000)
        counts.observe(dx: 900, dy: 1, sampleAgeNs: 20_000_001)
        counts.observe(dx: .nan, dy: 0, sampleAgeNs: 1)
        XCTAssertEqual(counts.near, 1)
        XCTAssertEqual(counts.intermediate, 1)
        XCTAssertEqual(counts.far, 1)
        XCTAssertEqual(counts.staleOrInvalid, 2)
    }

    func testRoutingDiagnosticPreservesMomentumAndVerticalOriginalIdentity() throws {
        let classified = LockedBox(false)
        let emitted = LockedBox(false)
        let tap = ScrollEventTap(
            classifyHandler: { _ in
                classified.set(true)
                return .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 4, fixedPtDelta: 4))
            }, tapDisabledHandler: { _ in false }, emitFailureHandler: { _ in }
        )
        tap.forceRunningStateForTesting(generation: 1)
        tap.emitOverrideForTesting = { _ in emitted.set(true); return .ok }
        tap.beginRoutingDiagnostics()
        for (x, y, momentum) in [(0, 8, 1), (0, 7, 2), (0, 0, 3), (4, 0, 2), (4, 7, 0)] {
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                             wheelCount: 2, wheel1: Int32(y), wheel2: Int32(x), wheel3: 0))
            event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: Int64(momentum))
            let before = ScrollEventTap.snapshotEvent(event, timestampNs: 1)
            let result = try XCTUnwrap(tap.handleTapEvent(generation: 1, proxy: nil, type: .scrollWheel, event: event))
            XCTAssertTrue(result.takeUnretainedValue() === event)
            XCTAssertEqual(ScrollEventTap.snapshotEvent(event, timestampNs: 1), before)
        }
        XCTAssertFalse(classified.get())
        XCTAssertFalse(emitted.get())
        let horizontal = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                             wheelCount: 2, wheel1: 0, wheel2: 4, wheel3: 0))
        XCTAssertNil(tap.handleTapEvent(generation: 1, proxy: nil, type: .scrollWheel, event: horizontal))
        XCTAssertTrue(emitted.get())
        let report = try XCTUnwrap(tap.endRoutingDiagnostics())
        XCTAssertEqual(report.seen, 6)
        XCTAssertEqual(report.original, 5)
        XCTAssertEqual(report.momentumOriginal, 4)
        XCTAssertEqual(report.verticalOrMixedOriginal, 3)
        XCTAssertEqual(report.horizontalOriginal, 2)
        XCTAssertEqual(report.horizontalOriginalReasons[.trackpadOrMomentumPhase], 1)
        XCTAssertEqual(report.horizontalOriginalReasons[.verticalOrMixedAxis], 1)
        XCTAssertEqual(report.reasons[.trackpadOrMomentumPhase], 2)
        XCTAssertEqual(report.reasons[.verticalOrMixedAxis], 3)
        XCTAssertEqual(report.consumed, 1)
        XCTAssertEqual(report.zoomPosted, 1)
        XCTAssertNil(tap.endRoutingDiagnostics())
        tap.stop()
    }

    func testTapDisableDiagnosticsSurvivePolicyDeniedRecovery() throws {
        let cases: [(CGEventType, Bool)] = [(.tapDisabledByTimeout, true), (.tapDisabledByUserInput, false)]
        for (type, timeout) in cases {
            let reported = LockedBox(false)
            let tap = ScrollEventTap(
                classifyHandler: { _ in .passThrough(.inactiveState) },
                tapDisabledHandler: { _ in false },
                tapRecoveryStoppedHandler: { reported.set(true) },
                emitFailureHandler: { _ in }
            )
            tap.forceRunningStateForTesting(generation: 1)
            tap.beginRoutingDiagnostics()
            let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                wheelCount: 2, wheel1: 0, wheel2: 1, wheel3: 0))
            let result = try XCTUnwrap(tap.handleTapEvent(generation: 1, proxy: nil, type: type, event: event))
            XCTAssertTrue(result.takeUnretainedValue() === event)
            XCTAssertFalse(tap.isRunning)
            XCTAssertTrue(reported.get())
            let report = try XCTUnwrap(tap.endRoutingDiagnostics())
            XCTAssertEqual(report.tapDisabledByTimeout, timeout ? 1 : 0)
            XCTAssertEqual(report.tapDisabledByUserInput, timeout ? 0 : 1)
            XCTAssertEqual(report.tapReenableIssued, 0)
            XCTAssertEqual(report.tapRecoveryStopped, 1)
            XCTAssertEqual(report.seen, 0, "Disable notifications are not scroll input")
            tap.stop()
        }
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

        // 6. Serialized emit/stop boundary: if stop() races while an emit is executing inside
        //    the generation lock, stop() waits until emit finishes, the emitted event IS consumed
        //    (never emitted AND passed through), and any subsequent callback neither emits nor consumes.
        let enteredEmit = DispatchSemaphore(value: 0)
        let boundaryEmitCount = LockedBox(0)
        let boundaryTap = ScrollEventTap(
            mode: .active,
            classifyHandler: { _ in
                .emitNativeZoom(NormalizedZoomDelta(isContinuous: true, primaryDelta: 4, fixedPtDelta: 4.0))
            },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in }
        )
        boundaryTap.emitOverrideForTesting = { _ in
            boundaryEmitCount.withLock { $0 += 1 }
            enteredEmit.signal()
            Thread.sleep(forTimeInterval: 0.04)
            return .ok
        }
        boundaryTap.forceRunningStateForTesting(generation: 9)

        let stopDone = expectation(description: "stop completes after in-flight serialized emit")
        DispatchQueue.global(qos: .userInitiated).async {
            enteredEmit.wait()
            boundaryTap.stop()
            stopDone.fulfill()
        }
        let firstOutcome = boundaryTap.handleTapEvent(
            generation: 9,
            proxy: nil,
            type: .scrollWheel,
            event: syntheticScroll
        )
        wait(for: [stopDone], timeout: 2.0)
        XCTAssertNil(firstOutcome, "Event emitted while generation was valid must be consumed, never also passed through")
        XCTAssertEqual(boundaryEmitCount.get(), 1)
        XCTAssertFalse(boundaryTap.isRunning)

        let afterStopOutcome = boundaryTap.handleTapEvent(
            generation: 9,
            proxy: nil,
            type: .scrollWheel,
            event: syntheticScroll
        )
        XCTAssertNotNil(afterStopOutcome, "Callback after stop() must pass through untouched")
        XCTAssertEqual(boundaryEmitCount.get(), 1, "Stopped generation must never emit again")
    }

    @MainActor
    func testOptionsPlusAgentEnumerationHandlesPIDCountLateAgentTruncationAndSpoofedPath() {
        // 1. 500 running PIDs with the real Logitech Options+ agent at index 495 (well past 500/4=125)
        //    and a spoofed /tmp path that must be rejected.
        let allPIDs: [pid_t] = (1...500).map { pid_t(10_000 + $0) }
        let lateAgentPID: pid_t = allPIDs[495]
        let spoofedPID: pid_t = allPIDs[10]

        let found = WheelSeeController.enumerateVerifiedOptionsPlusAgentPIDs(
            listPIDs: { buf, bufBytes in
                guard let buf else { return Int32(allPIDs.count) }
                let cap = Int(bufBytes) / MemoryLayout<pid_t>.size
                let toCopy = min(allPIDs.count, cap)
                for i in 0..<toCopy { buf[i] = allPIDs[i] }
                return Int32(toCopy)
            },
            pathForPID: { pid in
                if pid == lateAgentPID {
                    return "/Library/Application Support/Logitech.localized/LogiOptionsPlus/logioptionsplus_agent.app/Contents/MacOS/logioptionsplus_agent"
                }
                if pid == spoofedPID {
                    return "/tmp/Library/Application Support/Logitech.localized/LogiOptionsPlus/logioptionsplus_agent.app/Contents/MacOS/logioptionsplus_agent"
                }
                return "/usr/sbin/some_daemon"
            }
        )
        XCTAssertEqual(found, [lateAgentPID])

        // 2. Truncation retry: initial count reports 100 (so first buffer is 164), process table
        //    grows to 260 PIDs with the agent at index 250 -> retry doubles buffer and finds it!
        let grownPIDs: [pid_t] = (1...260).map { pid_t(20_000 + $0) }
        let grownAgentPID: pid_t = grownPIDs[250]
        var listCalls = 0
        let foundAfterRetry = WheelSeeController.enumerateVerifiedOptionsPlusAgentPIDs(
            listPIDs: { buf, bufBytes in
                guard let buf else { return 100 }
                listCalls += 1
                let cap = Int(bufBytes) / MemoryLayout<pid_t>.size
                let toCopy = min(grownPIDs.count, cap)
                for i in 0..<toCopy { buf[i] = grownPIDs[i] }
                return Int32(toCopy)
            },
            pathForPID: { pid in
                pid == grownAgentPID
                    ? "/Library/Application Support/Logitech/LogiOptionsPlus/logioptionsplus_agent.app/Contents/MacOS/logioptionsplus_agent"
                    : "/usr/bin/other"
            }
        )
        XCTAssertGreaterThanOrEqual(listCalls, 2)
        XCTAssertEqual(foundAfterRetry, [grownAgentPID])
    }

    func testKnownDriverPresenceDoesNotAuthorizeOpenLogi() {
        let paths = [
            "/Library/Application Support/Logitech/LogiOptionsPlus/logioptionsplus_agent.app/Contents/MacOS/logioptionsplus_agent",
            "/Applications/OpenLogi.app/Contents/Library/LoginItems/OpenLogiAgent.app/Contents/MacOS/openlogi-agent",
            "/tmp/openlogi-agent"
        ]
        func detect(_ selected: [String]) -> (presence: MouseDriverPresence, optionsPlusPIDs: Set<Int32>) {
            WheelSeeController.enumerateKnownDrivers(listPIDs: { buffer, _ in
                guard let buffer else { return Int32(selected.count) }
                for i in selected.indices { buffer[i] = pid_t(i + 1) }
                return Int32(selected.count)
            }, pathForPID: { selected[Int($0) - 1] })
        }
        let options = detect([paths[0]])
        XCTAssertEqual(options.optionsPlusPIDs, [1])
        let open = detect([paths[1], paths[2]])
        XCTAssertEqual(open.presence.openLogiCount, 1)
        XCTAssertTrue(open.optionsPlusPIDs.isEmpty)
        XCTAssertEqual(detect(paths).presence.openLogiCount, 1)
        XCTAssertTrue(detect(paths).presence.displayName.contains("ambiguous"))
        XCTAssertFalse(detect([]).presence.scanComplete)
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
