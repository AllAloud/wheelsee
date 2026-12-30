import CoreGraphics
import CWheelSeeSPI
import Foundation

/// Values are ephemeral within a selected horizontal candidate callback or
/// synthetic test. Diagnostics retain counts only, never payload/identity.
struct BackingScrollReading: Equatable {
    enum State: Equatable {
        case unavailable, absent, otherType, invalid, readable
    }
    let state: State
    let x: Double
    let y: Double
    let z: Double

    init(event: CGEvent) {
        var x = 0.0, y = 0.0, z = 0.0
        let result = ws_spi_read_backing_scroll(event, &x, &y, &z)
        switch result {
        case WSBackingAbsent: state = .absent
        case WSBackingOtherType: state = .otherType
        case WSBackingInvalid: state = .invalid
        case WSBackingReadable: state = .readable
        default: state = .unavailable
        }
        self.x = x; self.y = y; self.z = z
    }

    init(state: State, x: Double = 0, y: Double = 0, z: Double = 0) {
        self.state = state; self.x = x; self.y = y; self.z = z
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.state == rhs.state else { return false }
        guard lhs.state == .readable else { return true }
        return lhs.x == rhs.x && lhs.y == rhs.y && lhs.z == rhs.z
    }

    static func sameBackingObject(original: CGEvent, copy: CGEvent) -> Bool? {
        var same = false
        return ws_spi_compare_backing_identity(original, copy, &same) ? same : nil
    }
}

/// No coordinate, event displacement, source identifier or object address
/// is retained; unavailable is not treated as a zero payload.
public struct BackingScrollProbeCounts: Equatable, Sendable {
    public var attempted: UInt64 = 0
    public var unavailable: UInt64 = 0
    public var absent: UInt64 = 0
    public var otherTypeOrInvalid: UInt64 = 0
    public var readable: UInt64 = 0
    public var retainedHorizontal: UInt64 = 0
    public var originalChanged: UInt64 = 0
    public var sharedObject: UInt64 = 0
    public var distinctObject: UInt64 = 0

    mutating func observe(before: BackingScrollReading, originalAfter: BackingScrollReading,
                         copyAfter: BackingScrollReading, sameObject: Bool?) {
        attempted &+= 1
        if before.state == .readable && originalAfter.state == .readable && before != originalAfter {
            originalChanged &+= 1
        }
        if sameObject == true { sharedObject &+= 1 }
        else if sameObject == false { distinctObject &+= 1 }
        switch copyAfter.state {
        case .unavailable: unavailable &+= 1
        case .absent: absent &+= 1
        case .otherType, .invalid: otherTypeOrInvalid &+= 1
        case .readable:
            readable &+= 1
            if copyAfter.x != 0 { retainedHorizontal &+= 1 }
        }
    }
}
