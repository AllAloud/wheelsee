import Foundation

/// Aggregate facts at the annotated-session tap. "Driver" is source-PID equality
/// in the current attended session, never proof of the selected mouse or an
/// individual event's identity. No input values, coordinates or identifiers
/// are stored. All primary buckets are fixed-size and mutually exclusive; the momentum count is a horizontal subset.
public struct AnnotatedScrollEvidence: Equatable, Sendable {
    public enum Phase: Sendable, Equatable { case fresh, continuation, momentum }
    public enum Axis: Sendable { case horizontal, mixed, vertical, otherOrZero, invalid }

    public struct Counts: Equatable, Sendable {
        public private(set) var horizontal: UInt64 = 0
        public private(set) var mixed: UInt64 = 0
        public private(set) var horizontalMomentum: UInt64 = 0
        public private(set) var verticalFresh: UInt64 = 0
        public private(set) var verticalContinuation: UInt64 = 0
        public private(set) var verticalMomentum: UInt64 = 0
        public private(set) var otherOrZero: UInt64 = 0
        public private(set) var invalid: UInt64 = 0

        mutating func observe(axis: Axis, phase: Phase) {
            switch axis {
            case .horizontal:
                horizontal &+= 1
                if phase == .momentum { horizontalMomentum &+= 1 }
            case .mixed:
                mixed &+= 1
                if phase == .momentum { horizontalMomentum &+= 1 }
            case .vertical:
                switch phase {
                case .fresh: verticalFresh &+= 1
                case .continuation: verticalContinuation &+= 1
                case .momentum: verticalMomentum &+= 1
                }
            case .otherOrZero: otherOrZero &+= 1
            case .invalid: invalid &+= 1
            }
        }
    }

    public enum Status: String, Sendable, Equatable {
        case unavailable, observing, stopped, interrupted
    }

    public private(set) var status: Status = .unavailable
    public private(set) var driver = Counts()
    public private(set) var other = Counts()

    public init() {}

    public mutating func start() { self = .init(); status = .observing }

    public mutating func observe(axis: Axis, phase: Phase, verifiedDriver: Bool) {
        guard status == .observing else { return }
        if verifiedDriver { driver.observe(axis: axis, phase: phase) }
        else { other.observe(axis: axis, phase: phase) }
    }

    public mutating func stop() {
        if status == .observing { status = .stopped }
    }

    public mutating func interrupt() {
        if status == .observing { status = .interrupted }
    }
}
