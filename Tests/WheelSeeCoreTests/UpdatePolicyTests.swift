import Foundation
import XCTest
@testable import WheelSeeCore

final class UpdatePolicyTests: XCTestCase {
    private let key = Data(repeating: 3, count: 32).base64EncodedString()

    func testUpdatePolicyRejectsDowngradeWrongArchitectureAndInsecureURLs() throws {
        let policy = try XCTUnwrap(UpdatePolicy(
            feed: "https://example.invalid/appcast-arm64.xml", publicKey: key, build: "5", architecture: "arm64"))
        let correct = URL(string: "https://example.invalid/WheelSee-0.2.0-arm64.dmg")!
        XCTAssertTrue(policy.accepts(build: "6", fileURL: correct, contentLength: 1))
        for build in ["5", "4", "05", "0", "-1", "6.0", "18446744073709551616"] {
            XCTAssertFalse(policy.accepts(build: build, fileURL: correct, contentLength: 1))
        }
        for url in ["https://example.invalid/WheelSee-0.2.0-x86_64.dmg",
                    "http://example.invalid/WheelSee-0.2.0-arm64.dmg",
                    "https://u:p@example.invalid/WheelSee-0.2.0-arm64.dmg",
                    "https://example.invalid/WheelSee-0.2.0-arm64.dmg?query=x"] {
            XCTAssertFalse(policy.accepts(build: "6", fileURL: URL(string: url), contentLength: 1))
        }
        XCTAssertTrue(policy.accepts(build: "6", fileURL: URL(string: "https://example.invalid/WheelSee-0.2.0-arm64.zip"), contentLength: 1))
        XCTAssertFalse(policy.accepts(build: "6", fileURL: URL(string: "https://example.invalid/WheelSee-0.2.0-arm64.dmg#fragment"), contentLength: 1))
        XCTAssertFalse(policy.accepts(build: "6", fileURL: URL(string: "https://example.invalid/WheelSee-0.2.0-arm64.pkg"), contentLength: 1))
        let intel = try XCTUnwrap(UpdatePolicy(feed: "https://example.invalid/appcast-x86_64.xml", publicKey: key, build: "5", architecture: "x86_64"))
        XCTAssertFalse(intel.accepts(build: "6", fileURL: correct, contentLength: 1))
        XCTAssertTrue(intel.accepts(build: "6", fileURL: URL(string: "https://example.invalid/WheelSee-0.2.0-x86_64.dmg"), contentLength: 1))
        XCTAssertFalse(policy.accepts(build: "6", fileURL: nil, contentLength: 1))
        XCTAssertFalse(policy.accepts(build: "6", fileURL: correct, contentLength: 0))
        XCTAssertNil(UpdatePolicy(feed: "http://example.invalid/appcast-arm64.xml", publicKey: key, build: "5", architecture: "arm64"))
        XCTAssertNil(UpdatePolicy(feed: "https://example.invalid/appcast-x86_64.xml", publicKey: key, build: "5", architecture: "arm64"))
        XCTAssertNil(UpdatePolicy(feed: "https://example.invalid/appcast-arm64.xml", publicKey: "bad", build: "5", architecture: "arm64"))
    }
}
