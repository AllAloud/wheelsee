import Foundation

/// Constants matching CWheelSeeSPI.h (verified against Apple WebKit CoreGraphicsTestSPI.h).
public enum WheelSeeEventConstants {
    public static let originMarker: Int64 = 0x5753_4545_5A4F_4F4D // "WSEEZOOM"
    public static let eventTypeField55: UInt32 = 55
    public static let nativeZoomEventType: Int64 = 28
    public static let gestureEventType: Int64 = 29
}

/// Active keyboard modifier flags present on a scroll event.
/// WheelSee never taps keyboard events; it only inspects modifier flags already attached
/// to a scroll event so modifier+scroll gestures (Control+scroll, Shift+vertical, etc.)
/// always pass through untouched.
public struct ModifierFlags: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let shift = ModifierFlags(rawValue: 1 << 0)
    public static let control = ModifierFlags(rawValue: 1 << 1)
    public static let option = ModifierFlags(rawValue: 1 << 2)
    public static let command = ModifierFlags(rawValue: 1 << 3)
    public static let secondaryFn = ModifierFlags(rawValue: 1 << 4)

    /// Any standard macOS shortcut or system-zoom modifier.
    public static let blockingModifiers: ModifierFlags = [.shift, .control, .option, .command]

    public var hasBlockingModifier: Bool {
        !intersection(.blockingModifiers).isEmpty
    }
}

/// Complete, immutable snapshot of a scroll CGEvent taken at tap entry before any writes.
public struct ScrollEventSnapshot: Sendable, Equatable {
    public let timestampNs: UInt64
    public let eventTypeField55: Int64
    public let userData: Int64
    /// Positive sender IOKit registry ID if available from the event; 0 if absent/stripped.
    public let senderID: UInt64
    /// Live source Unix PID; an additional Options+ provenance check only, never sufficient alone.
    public let sourceProcessID: Int32
    public let isContinuous: Bool
    public let scrollPhase: Int64
    public let momentumPhase: Int64
    public let modifiers: ModifierFlags

    public let lineAxis1: Int64
    public let lineAxis2: Int64
    public let lineAxis3: Int64

    public let pointAxis1: Int64
    public let pointAxis2: Int64
    public let pointAxis3: Int64

    public let fixedPtAxis1: Double
    public let fixedPtAxis2: Double
    public let fixedPtAxis3: Double

    public init(
        timestampNs: UInt64,
        eventTypeField55: Int64 = 22,
        userData: Int64 = 0,
        senderID: UInt64 = 0,
        sourceProcessID: Int32 = 0,
        isContinuous: Bool = false,
        scrollPhase: Int64 = 0,
        momentumPhase: Int64 = 0,
        modifiers: ModifierFlags = [],
        lineAxis1: Int64 = 0,
        lineAxis2: Int64 = 0,
        lineAxis3: Int64 = 0,
        pointAxis1: Int64 = 0,
        pointAxis2: Int64 = 0,
        pointAxis3: Int64 = 0,
        fixedPtAxis1: Double = 0.0,
        fixedPtAxis2: Double = 0.0,
        fixedPtAxis3: Double = 0.0
    ) {
        self.timestampNs = timestampNs
        self.eventTypeField55 = eventTypeField55
        self.userData = userData
        self.senderID = senderID
        self.sourceProcessID = sourceProcessID
        self.isContinuous = isContinuous
        self.scrollPhase = scrollPhase
        self.momentumPhase = momentumPhase
        self.modifiers = modifiers
        self.lineAxis1 = lineAxis1
        self.lineAxis2 = lineAxis2
        self.lineAxis3 = lineAxis3
        self.pointAxis1 = pointAxis1
        self.pointAxis2 = pointAxis2
        self.pointAxis3 = pointAxis3
        self.fixedPtAxis1 = fixedPtAxis1
        self.fixedPtAxis2 = fixedPtAxis2
        self.fixedPtAxis3 = fixedPtAxis3
    }

    public var hasNonZeroVerticalAxis: Bool {
        lineAxis1 != 0 || pointAxis1 != 0 || (fixedPtAxis1.isFinite && abs(fixedPtAxis1) > 1e-9)
    }

    public var hasNonZeroTertiaryAxis: Bool {
        lineAxis3 != 0 || pointAxis3 != 0 || (fixedPtAxis3.isFinite && abs(fixedPtAxis3) > 1e-9)
    }

    public var hasNonZeroVerticalOrTertiaryAxis: Bool {
        let eps = 1e-9
        return lineAxis1 != 0
            || pointAxis1 != 0
            || (fixedPtAxis1.isFinite && abs(fixedPtAxis1) > eps)
            || lineAxis3 != 0
            || pointAxis3 != 0
            || (fixedPtAxis3.isFinite && abs(fixedPtAxis3) > eps)
    }

    public var hasNonZeroHorizontalAxis: Bool {
        let eps = 1e-9
        return lineAxis2 != 0
            || pointAxis2 != 0
            || (fixedPtAxis2.isFinite && abs(fixedPtAxis2) > eps)
    }
}

public enum HIDWheelAxis: String, Sendable, Equatable {
    case horizontal
    case vertical
}

/// Nonexclusive raw HID input observation from IOHIDManager.
public struct RawHIDWheelSample: Sendable, Equatable {
    public let timestampNs: UInt64
    public let registryEntryID: UInt64
    public let axis: HIDWheelAxis
    public let rawDelta: Int64

    public init(
        timestampNs: UInt64,
        registryEntryID: UInt64,
        axis: HIDWheelAxis,
        rawDelta: Int64
    ) {
        self.timestampNs = timestampNs
        self.registryEntryID = registryEntryID
        self.axis = axis
        self.rawDelta = rawDelta
    }
}
