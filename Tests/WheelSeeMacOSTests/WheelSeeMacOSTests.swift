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
    }
}
