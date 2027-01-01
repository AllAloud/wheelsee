import CoreGraphics
import XCTest
@testable import WheelSeeCore
@testable import WheelSeeMacOS

final class AnnotatedScrollProbeTests: XCTestCase {
    func testAnnotatedProbeReadsPublicAxesOnlyAndNeverMutates() throws {
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: 0, wheel2: 5, wheel3: 0))
        event.setIntegerValueField(.eventSourceUnixProcessID, value: 73)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        let before = ScrollEventTap.snapshotEvent(event, timestampNs: 1)
        let timestamp = event.timestamp
        let location = event.location
        var evidence = AnnotatedScrollEvidence()
        evidence.start()
        AnnotatedScrollProbe.observe(event, verifiedDriverPID: 73, evidence: &evidence)
        XCTAssertEqual(evidence.driver.horizontal, 1)
        XCTAssertEqual(evidence.other.horizontal, 0)
        XCTAssertEqual(ScrollEventTap.snapshotEvent(event, timestampNs: 1), before)
        XCTAssertEqual(event.timestamp, timestamp)
        XCTAssertEqual(event.location, location)
        AnnotatedScrollProbe.observe(event, verifiedDriverPID: nil, evidence: &evidence)
        XCTAssertEqual(evidence.other.horizontal, 1)
    }

    func testListenOnlyAnnotatedCallbackSkipsClassifierAndReturnsOriginal() throws {
        let counts = LockedBox(AnnotatedScrollEvidence())
        counts.withLock { $0.start() }
        let tap = ScrollEventTap(mode: .listenOnly,
            classifyHandler: { _ in XCTFail("Annotated listener classified an event"); return .passThrough(.inactiveState) },
            annotatedDiagnosticObserver: { event in
                counts.withLock { AnnotatedScrollProbe.observe(event, verifiedDriverPID: nil, evidence: &$0) }
            },
            tapDisabledHandler: { _ in false },
            emitFailureHandler: { _ in XCTFail("Annotated listener attempted to emit") })
        tap.forceRunningStateForTesting(generation: 1)
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: 0, wheel2: 5, wheel3: 0))
        let result = tap.handleTapEvent(generation: 1, proxy: nil, type: .scrollWheel, event: event)
        XCTAssertTrue(result?.takeUnretainedValue() === event)
        XCTAssertEqual(counts.get().other.horizontal, 1)
        XCTAssertEqual(tap.recordedEventCount, 0)
        _ = tap.handleTapEvent(generation: 0, proxy: nil, type: .scrollWheel, event: event)
        XCTAssertEqual(counts.get().other.horizontal, 1)
    }
    func testExpiredPrimaryDiagnosticDoesNotAffectRouting() throws {
        let tap = ScrollEventTap(
            classifyHandler: { _ in .passThrough(.unselectedOrUnknownSender) },
            tapDisabledHandler: { _ in false }, emitFailureHandler: { _ in })
        tap.forceRunningStateForTesting(generation: 1)
        tap.beginRoutingDiagnostics(deadlineNs: 0)
        let event = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
            wheelCount: 2, wheel1: 0, wheel2: 5, wheel3: 0))
        let result = try XCTUnwrap(tap.handleTapEvent(generation: 1,
            proxy: nil, type: .scrollWheel, event: event))
        XCTAssertTrue(result.takeUnretainedValue() === event)
        XCTAssertEqual(tap.endRoutingDiagnostics()?.seen, 0)
    }
}
