import AppKit
import XCTest

final class AppIconTests: XCTestCase {
    func testICNSNativeDecodingAndTransparentCornersAtAllResolutions() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("assets/WheelSee.icns"))
        XCTAssertNotNil(NSImage(data: data))
        func uint32(_ offset: Int) -> Int {
            data[offset..<offset + 4].reduce(0) { ($0 << 8) | Int($1) }
        }
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "icns")
        XCTAssertEqual(uint32(4), data.count)
        let expected: [String: Int] = ["icp4":16, "icp5":32, "icp6":64, "ic07":128,
            "ic08":256, "ic09":512, "ic10":1024, "ic11":32, "ic12":64, "ic13":256, "ic14":512]
        var seen = Set<String>()
        var offset = 8
        while offset < data.count {
            XCTAssertGreaterThanOrEqual(data.count - offset, 8)
            let tag = String(decoding: data[offset..<offset + 4], as: UTF8.self)
            let count = uint32(offset + 4)
            guard let size = expected[tag], count > 8, count <= data.count - offset else {
                XCTFail("Unexpected ICNS representation: \(tag)"); return
            }
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: data.subdata(in: offset + 8..<offset + count)))
            XCTAssertEqual(bitmap.pixelsWide, size)
            XCTAssertEqual(bitmap.pixelsHigh, size)
            XCTAssertTrue(bitmap.hasAlpha)
            for x in [0, size - 1] { for y in [0, size - 1] {
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 0, accuracy: 0.001)
            }}
            XCTAssertTrue(seen.insert(tag).inserted)
            offset += count
        }
        XCTAssertEqual(seen, Set(expected.keys))
    }
}
