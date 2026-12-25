import Foundation
import XCTest
@testable import WheelSeeCore
@testable import WheelSeeMacOS

final class SetupResumeStoreTests: XCTestCase {
    func testCheckpointSurvivesRelaunchSeparatelyFromCalibrationAndClears() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wheelsee-setup-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let prefs = PreferencesStore(fileURL: dir.appendingPathComponent("preferences.json"))
        let url = dir.appendingPathComponent("setup-resume.json")
        let store = SetupResumeStore(fileURL: url)
        XCTAssertNil(store.load())
        let previous = WheelSeePreferences(isEnabled: false, sensitivity: 2.5)
        XCTAssertTrue(prefs.save(previous))
        let checkpoint = SetupCheckpoint(selectedDeviceKey: "locally-selected", nativeZoomAcknowledged: true)
        XCTAssertTrue(store.save(checkpoint))
        let relaunched = SetupResumeStore(fileURL: url)
        XCTAssertEqual(relaunched.load(), checkpoint)
        XCTAssertEqual(prefs.load(), previous)
        relaunched.clear()
        XCTAssertNil(store.load())
        XCTAssertEqual(prefs.load(), previous)
        try Data("corrupt".utf8).write(to: url)
        XCTAssertNil(store.load())
    }
}
