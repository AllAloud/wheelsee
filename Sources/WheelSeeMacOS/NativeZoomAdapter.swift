import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore

public enum NativeZoomPostLocation: String, Sendable, CaseIterable {
    case session = "session"
    case hid = "hid"

    public init(destination: ZoomPostDestination) {
        switch destination {
        case .session: self = .session
        case .hid: self = .hid
        }
    }

    public var destination: ZoomPostDestination {
        switch self {
        case .session: return .session
        case .hid: return .hid
        }
    }

    public var cgTapLocation: CGEventTapLocation {
        switch self {
        case .session: return .cgSessionEventTap
        case .hid: return .cghidEventTap
        }
    }
}

/// Result of constructing and posting a native macOS Accessibility Zoom `CGEvent`.
///
/// Platform limitation: `CGEvent.post(tap:)` returns `Void`, and macOS provides no
/// per-event acknowledgment of WindowServer delivery or actual visual magnification.
/// `succeeded == true` strictly means the event was constructed in memory, private
/// field 55 read back as `28`, and `CGEvent.post(tap:)` was invoked. Actual visual
/// magnification MUST be established through attended calibration and re-verified
/// whenever the macOS version, post destination, or native Zoom settings change.
public struct NativeZoomEmitResult: Sendable, Equatable {
    public let succeeded: Bool
    public let constructStatus: Int32
    public let reason: String?

    public static let ok = NativeZoomEmitResult(succeeded: true, constructStatus: 0, reason: nil)
}

/// Isolated, guarded native macOS Accessibility Zoom event emitter.
///
/// Uses independently documented Apple WebKit CoreGraphicsTestSPI.h integer constants
/// (event type field 55 -> native Zoom type 28) via CWheelSeeSPI.
/// Never synthesizes keyboard modifiers, application pinch gestures, or custom overlays.
/// Fails open on any construction or verification failure.
public final class NativeZoomAdapter: @unchecked Sendable {
    public let postLocation: NativeZoomPostLocation
    private let eventSource: CGEventSource?

    public static var currentOSVersionString: String {
        ProcessInfo.processInfo.operatingSystemVersionString
    }

    public init(postLocation: NativeZoomPostLocation = .session) {
        self.postLocation = postLocation
        let source = CGEventSource(stateID: .privateState)
        // Never suppress physical input when posting a WheelSee-generated event.
        // Settings apply only to this private source, not global mouse or keyboard state.
        if let source {
            source.localEventsSuppressionInterval = 0
            let allLocalEvents: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
            source.setLocalEventsFilterDuringSuppressionState(allLocalEvents, state: .eventSuppressionStateSuppressionInterval)
            source.setLocalEventsFilterDuringSuppressionState(allLocalEvents, state: .eventSuppressionStateRemoteMouseDrag)
        }
        self.eventSource = source
    }

    internal var permitsLocalInputForTesting: Bool {
        guard let eventSource, eventSource.localEventsSuppressionInterval == 0 else { return false }
        let all: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
        for state in [CGEventSuppressionState.eventSuppressionStateSuppressionInterval, .eventSuppressionStateRemoteMouseDrag] {
            if !eventSource.getLocalEventsFilterDuringSuppressionState(state).isSuperset(of: all) { return false }
        }
        return true
    }

    /// Side-effect-free check that creating and stamping field 55 = 28 succeeds in memory.
    /// Does NOT prove visual screen magnification (which requires attended hardware calibration).
    public static func performInMemorySelfCheck() -> Bool {
        ws_spi_zoom_field_self_check()
    }

    /// Constructs a marked native Zoom CGEvent without posting it (useful for deterministic tests).
    public func constructEvent(for delta: NormalizedZoomDelta) -> (event: CGEvent?, status: WSZoomConstructStatus) {
        var status = WSZoomConstructNullEvent
        let event = ws_cgevent_create_native_zoom(
            eventSource,
            delta.isContinuous,
            delta.primaryDelta,
            delta.fixedPtDelta,
            WheelSeeEventConstants.originMarker,
            &status
        )
        return (event, status)
    }

    /// Constructs and posts one native macOS Accessibility Zoom event.
    ///
    /// Returns `.succeeded == false` if construction or field-55 readback verification fails
    /// so the caller MUST pass the original user event through untouched and disarm.
    ///
    /// Note: `.ok` confirms in-memory construction, field-55 readback (`28`), and `CGEvent.post`
    /// handoff ONLY — macOS offers no OS-level confirmation that Accessibility Zoom delivered
    /// the event or changed screen magnification.
    public func emit(delta: NormalizedZoomDelta) -> NativeZoomEmitResult {
        guard eventSource != nil else {
            return NativeZoomEmitResult(succeeded: false, constructStatus: -1, reason: "Private event source unavailable")
        }
        let (maybeEvent, status) = constructEvent(for: delta)
        guard let event = maybeEvent, status == WSZoomConstructOK else {
            return NativeZoomEmitResult(
                succeeded: false,
                constructStatus: Int32(status.rawValue),
                reason: "Native zoom event construction failed (status=\(status.rawValue))"
            )
        }
        event.post(tap: postLocation.cgTapLocation)
        return .ok
    }
}
