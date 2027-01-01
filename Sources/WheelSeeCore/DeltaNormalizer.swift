import Foundation

/// User-configured zoom direction for thumbwheel movement.
public enum ZoomDirection: String, Codable, Sendable, CaseIterable, Equatable {
    case normal
    case inverted

    public var signMultiplier: Double {
        switch self {
        case .normal: return 1.0
        case .inverted: return -1.0
        }
    }

    public var displayName: String {
        switch self {
        case .normal: return "Normal"
        case .inverted: return "Inverted"
        }
    }
}

/// Single authoritative output payload for native macOS Accessibility Zoom.
public struct NormalizedZoomDelta: Sendable, Equatable {
    public let isContinuous: Bool
    /// Signed integer delta in pixels (when continuous) or lines (when discrete).
    public let primaryDelta: Int32
    /// Matching signed floating-point delta for fixed-point 16.16 precision.
    public let fixedPtDelta: Double

    public init(isContinuous: Bool, primaryDelta: Int32, fixedPtDelta: Double) {
        self.isContinuous = isContinuous
        self.primaryDelta = primaryDelta
        self.fixedPtDelta = fixedPtDelta
    }
}

public enum NormalizationOutcome: Sendable, Equatable {
    case emit(NormalizedZoomDelta)
    case absorbSubUnitCarry
    case zeroInput
}

/// Deterministic, single-unit displacement normalizer with bounded fractional carry.
/// Never sums overlapping line/point/fixed-point fields.
/// Clears carry immediately on direction reversal, idle gap, or state reset.
public struct DeltaNormalizer: Sendable, Equatable {
    public static let minSensitivity: Double = 0.1
    public static let maxSensitivity: Double = 5.0
    public static let defaultIdleResetNs: UInt64 = 250_000_000 // 250 ms
    public static let maxClampedPrimaryDelta: Int32 = 500

    public private(set) var fractionalCarry: Double = 0.0
    public private(set) var lastAcceptedTimestampNs: UInt64?
    public let idleResetNs: UInt64

    public init(idleResetNs: UInt64 = DeltaNormalizer.defaultIdleResetNs) {
        self.idleResetNs = idleResetNs
    }

    public mutating func reset() {
        fractionalCarry = 0.0
        lastAcceptedTimestampNs = nil
    }

    public static func clampSensitivity(_ value: Double) -> Double {
        guard value.isFinite else { return 1.0 }
        return min(max(value, minSensitivity), maxSensitivity)
    }

    /// Selects exactly ONE authoritative horizontal displacement value from the
    /// snapshotted scroll event without ever summing overlapping units.
    public static func authoritativeHorizontalDelta(from snapshot: ScrollEventSnapshot) -> (isContinuous: Bool, value: Double)? {
        let eps = 1e-9
        if snapshot.isContinuous {
            if snapshot.pointAxis2 != 0 {
                return (true, Double(snapshot.pointAxis2))
            }
            if snapshot.fixedPtAxis2.isFinite && abs(snapshot.fixedPtAxis2) > eps {
                return (true, snapshot.fixedPtAxis2)
            }
            if snapshot.lineAxis2 != 0 {
                return (true, Double(snapshot.lineAxis2))
            }
            return nil
        } else {
            if snapshot.fixedPtAxis2.isFinite && abs(snapshot.fixedPtAxis2) > eps {
                return (false, snapshot.fixedPtAxis2)
            }
            if snapshot.lineAxis2 != 0 {
                return (false, Double(snapshot.lineAxis2))
            }
            if snapshot.pointAxis2 != 0 {
                return (true, Double(snapshot.pointAxis2))
            }
            return nil
        }
    }

    public mutating func normalize(
        snapshot: ScrollEventSnapshot,
        direction: ZoomDirection,
        sensitivity: Double
    ) -> NormalizationOutcome {
        guard let authoritative = Self.authoritativeHorizontalDelta(from: snapshot) else {
            return .zeroInput
        }

        let clampedSens = Self.clampSensitivity(sensitivity)
        let scaled = authoritative.value * direction.signMultiplier * clampedSens
        guard scaled.isFinite && abs(scaled) > 1e-9 else {
            return .zeroInput
        }

        // Clear stale carry on idle gap or timestamp regression.
        if let lastTs = lastAcceptedTimestampNs {
            if snapshot.timestampNs < lastTs || (snapshot.timestampNs - lastTs) > idleResetNs {
                fractionalCarry = 0.0
            }
        }
        lastAcceptedTimestampNs = snapshot.timestampNs

        // Clear residual carry immediately on direction reversal so reversals feel crisp.
        if fractionalCarry != 0.0 && (fractionalCarry * scaled) < 0.0 {
            fractionalCarry = 0.0
        }

        let accumulated = scaled + fractionalCarry
        let truncated = accumulated.rounded(.towardZero)

        if abs(truncated) < 1.0 {
            // Keep sub-unit residual bounded in (-1, 1) so slow fine rolls accumulate smoothly.
            fractionalCarry = accumulated
            return .absorbSubUnitCarry
        }

        // Clamp in the finite floating-point domain before converting.
        // An extreme but finite input can exceed Int64's range (including
        // Double(Int64.max), which rounds upward). Converting first traps.
        let limit = Double(Self.maxClampedPrimaryDelta)
        let primary = Int32(max(-limit, min(limit, truncated)))
        let residual = accumulated - Double(primary)
        // Only keep residual within (-1, 1); if clamped at extreme speed, drop overflow carry.
        fractionalCarry = abs(residual) < 1.0 ? residual : 0.0

        return .emit(
            NormalizedZoomDelta(
                isContinuous: authoritative.isContinuous,
                primaryDelta: primary,
                fixedPtDelta: Double(primary)
            )
        )
    }
}
