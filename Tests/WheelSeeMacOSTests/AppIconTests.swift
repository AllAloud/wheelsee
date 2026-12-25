import AppKit
import XCTest

final class AppIconTests: XCTestCase {
    func testTransparentAppIconMaster() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("assets/WheelSeeAppIcon.png")
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: url)))
        XCTAssertEqual(bitmap.pixelsWide, 1024)
        XCTAssertEqual(bitmap.pixelsHigh, 1024)
        XCTAssertTrue(bitmap.hasAlpha)
        for x in [0, 1023] { for y in [0, 1023] {
            XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 0, accuracy: 0.001)
        }}
        XCTAssertGreaterThan(try XCTUnwrap(bitmap.colorAt(x: 512, y: 512)).alphaComponent, 0.95)
    }
}
