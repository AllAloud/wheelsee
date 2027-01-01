import XCTest
@testable import WheelSeeCore

final class AnnotatedScrollEvidenceTests: XCTestCase {
    func testAggregateSourceAndPhaseBucketsNeverAdmitASelectedIdentity() {
        var sample = AnnotatedScrollEvidence()
        sample.observe(axis: .horizontal, phase: .fresh, verifiedDriver: true)
        XCTAssertEqual(sample.driver.horizontal, 0)
        XCTAssertEqual(sample.status, .unavailable)
        sample.start()
        sample.observe(axis: .horizontal, phase: .fresh, verifiedDriver: true)
        sample.observe(axis: .mixed, phase: .momentum, verifiedDriver: true)
        sample.observe(axis: .vertical, phase: .fresh, verifiedDriver: true)
        sample.observe(axis: .vertical, phase: .continuation, verifiedDriver: true)
        sample.observe(axis: .vertical, phase: .momentum, verifiedDriver: true)
        sample.observe(axis: .horizontal, phase: .momentum, verifiedDriver: false)
        sample.observe(axis: .invalid, phase: .fresh, verifiedDriver: false)
        sample.observe(axis: .otherOrZero, phase: .continuation, verifiedDriver: false)
        XCTAssertEqual(sample.driver.horizontal, 1)
        XCTAssertEqual(sample.driver.mixed, 1)
        XCTAssertEqual(sample.driver.horizontalMomentum, 1)
        XCTAssertEqual(sample.driver.verticalFresh, 1)
        XCTAssertEqual(sample.driver.verticalContinuation, 1)
        XCTAssertEqual(sample.driver.verticalMomentum, 1)
        XCTAssertEqual(sample.other.horizontal, 1)
        XCTAssertEqual(sample.other.horizontalMomentum, 1)
        XCTAssertEqual(sample.other.invalid, 1)
        XCTAssertEqual(sample.other.otherOrZero, 1)
        sample.interrupt()
        sample.observe(axis: .horizontal, phase: .fresh, verifiedDriver: true)
        sample.stop()
        XCTAssertEqual(sample.status, .interrupted)
        XCTAssertEqual(sample.driver.horizontal, 1)
        sample.start()
        XCTAssertEqual(sample.driver.horizontal, 0)
        sample.stop()
        XCTAssertEqual(sample.status, .stopped)
    }
}
