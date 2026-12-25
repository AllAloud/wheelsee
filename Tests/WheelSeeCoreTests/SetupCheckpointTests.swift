import Foundation
import XCTest
@testable import WheelSeeCore

final class SetupCheckpointTests: XCTestCase {
    func testOnlyMissingPermissionPagesAppearAndResumeUsesLiveState() {
        let checkpoint = SetupCheckpoint(selectedDeviceKey: "selected")
        for ax in [false, true] {
            for im in [false, true] {
                let permissions = PermissionSnapshot(accessibilityGranted: ax, inputMonitoringGranted: im)
                let expected: SetupCheckpoint.Stage = !ax ? .accessibility : (!im ? .inputMonitoring : .nativeZoom)
                XCTAssertEqual(checkpoint.nextStage(deviceIsAvailable: true, permissions: permissions), expected)
                XCTAssertEqual(checkpoint.nextStage(deviceIsAvailable: false, permissions: permissions), .chooseMouse)
            }
        }
        let both = PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true)
        XCTAssertEqual(SetupCheckpoint().nextStage(deviceIsAvailable: true, permissions: both), .chooseMouse)
    }

    func testOptionalPermissionAndResumeCanNeverRestoreVisualConfirmation() throws {
        let original = SetupCheckpoint(selectedDeviceKey: "selected", inputMonitoringSkipped: true, nativeZoomAcknowledged: true)
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(SetupCheckpoint.self, from: encoded)
        XCTAssertEqual(decoded, original)
        let onlyAX = PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: false)
        XCTAssertEqual(decoded.nextStage(deviceIsAvailable: true, permissions: onlyAX), .rollWheel)
        let revoked = PermissionSnapshot(accessibilityGranted: false, inputMonitoringGranted: true)
        XCTAssertEqual(decoded.nextStage(deviceIsAvailable: true, permissions: revoked), .accessibility)
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("registryEntryID"))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains("nativeZoomVerified"))
    }
}
