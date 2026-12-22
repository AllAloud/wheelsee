import XCTest
@testable import WheelSeeCore

final class WheelSeeConstantsTests: XCTestCase {
    func testDocumentedConstants() {
        XCTAssertEqual(WheelSeeConstants.bundleIdentifier, "org.allaloud.wheelsee")
        XCTAssertEqual(WheelSeeConstants.eventTypeFieldRawValue, 55)
        XCTAssertEqual(WheelSeeConstants.nativeZoomEventTypeRawValue, 28)
        XCTAssertNotEqual(
            WheelSeeConstants.nativeZoomEventTypeRawValue,
            WheelSeeConstants.gestureEventTypeRawValue
        )
        XCTAssertNotEqual(WheelSeeConstants.originMarkerMagic, 0)
    }
}
