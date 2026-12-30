import Foundation
import CoreGraphics

/// Validated full-screen viewport math; no coordinate guess if the current
/// zoom mode, display, transform or physical pointer is ambiguous.
public struct VerticalZoomGeometry: Equatable, Sendable {
    public let display: CGRect
    public let center: CGPoint
    public let factor: Double

    public init(display: CGRect, center: CGPoint, factor: Double) {
        self.display = display
        self.center = center
        self.factor = factor
    }

    public func isConsistent(with other: Self) -> Bool {
        display == other.display && factor.isFinite && other.factor.isFinite
            && abs(factor - other.factor) <= 0.001
            && abs(center.x - other.center.x) <= 1 && abs(center.y - other.center.y) <= 1
    }

    public func map(physical: CGPoint) -> CGPoint? {
        guard display.origin.x.isFinite, display.origin.y.isFinite,
              display.width.isFinite, display.height.isFinite,
              display.width > 0, display.height > 0,
              center.x.isFinite, center.y.isFinite, factor.isFinite, factor > 1.0001,
              factor <= 40, physical.x.isFinite, physical.y.isFinite,
              physical.x >= display.minX, physical.x <= display.maxX,
              physical.y >= display.minY, physical.y <= display.maxY else { return nil }
        let halfWidth = display.width / (2 * factor)
        let halfHeight = display.height / (2 * factor)
        // One-point edge rounding is expected; materially out-of-display
        // viewports are unsupported (no clamping a bogus transform into validity).
        guard center.x >= display.minX + halfWidth - 1,
              center.x <= display.maxX - halfWidth + 1,
              center.y >= display.minY + halfHeight - 1,
              center.y <= display.maxY - halfHeight + 1 else { return nil }
        let x = center.x + (physical.x - display.midX) / factor
        let y = center.y + (physical.y - display.midY) / factor
        return CGPoint(x: min(max(x, display.minX), display.maxX),
                       y: min(max(y, display.minY), display.maxY))
    }
}

public enum VerticalLocationPolicy {
    public static func isFreshEvent(timestampNs: UInt64, nowNs: UInt64) -> Bool {
        timestampNs > 0 && nowNs >= timestampNs && nowNs - timestampNs <= 25_000_000
    }

    public static func geometryTarget(event: CGPoint, physical: CGPoint,
                                      geometry: VerticalZoomGeometry) -> CGPoint? {
        // Do not apply a second transform if the event already differs from
        // the independently sampled physical pointer. Uncertain input is original.
        guard event.x.isFinite, event.y.isFinite, physical.x.isFinite, physical.y.isFinite,
              max(abs(event.x - physical.x), abs(event.y - physical.y)) <= 2,
              let logical = geometry.map(physical: physical),
              max(abs(logical.x - event.x), abs(logical.y - event.y)) > 16 else { return nil }
        return logical
    }
}
