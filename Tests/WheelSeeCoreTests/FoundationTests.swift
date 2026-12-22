import CWheelSeeSPI
import XCTest
@testable import WheelSeeCore

final class FoundationTests: XCTestCase {
    func testConstantsMatchDocumentedValues() {
        XCTAssertEqual(WheelSeeConstants.bundleIdentifier, "org.allaloud.wheelsee")
        XCTAssertEqual(WheelSeeConstants.eventTypeField, WHEELSEESPI_EVENT_TYPE_FIELD)
        XCTAssertEqual(WheelSeeConstants.nativeZoomEventType, WHEELSEESPI_EVENT_TYPE_ZOOM)
        XCTAssertNotEqual(WheelSeeConstants.originMarker, 0)
    }

    func testSPIProbeDoesNotCrash() {
        let caps = wheelsee_spi_probe_capabilities()
        // On real macOS runners, CoreGraphics should allow stamping field 55 = 28
        // on a freshly created local scroll event (without posting it).
        XCTAssertTrue(caps.zoom_field_roundtrip_ok)
    }
}
