import Foundation

/// No inferred magnification transform. Require two same-coordinate current
/// pointer references to agree, and a meaningful discrepancy from the event.
public enum VerticalLocationPolicy {
    public static func isFreshEvent(timestampNs: UInt64, nowNs: UInt64) -> Bool {
        timestampNs > 0 && nowNs >= timestampNs && nowNs - timestampNs <= 25_000_000
    }

    public static func shouldCorrect(eventX: Double, eventY: Double,
        pointerX: Double, pointerY: Double,
        referenceMismatchX: Double, referenceMismatchY: Double) -> Bool {
        guard eventX.isFinite, eventY.isFinite, pointerX.isFinite, pointerY.isFinite, referenceMismatchX.isFinite, referenceMismatchY.isFinite,
              max(abs(referenceMismatchX), abs(referenceMismatchY)) <= 2 else { return false }
        return max(abs(pointerX - eventX), abs(pointerY - eventY)) > 16
    }
}
