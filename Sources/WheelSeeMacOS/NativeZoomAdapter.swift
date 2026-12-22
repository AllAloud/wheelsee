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

    public init(postLocation: NativeZoomPostLocation = .session) {
        self.postLocation = postLocation
        self.eventSource = CGEventSource(stateID: .privateState)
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
    /// Returns `.succeeded == false` if construction or field-55 verification fails so
    /// the caller MUST pass the original user event through untouched.
    public func emit(delta: NormalizedZoomDelta) -> NativeZoomEmitResult {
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
