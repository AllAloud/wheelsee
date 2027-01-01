import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore

/// Ephemeral same-window witness; never persisted or shown in diagnostics.
public struct VerticalWindowWitness: Sendable {
    let windowID: Int64
    let ownerPID: Int64
    let bounds: CGRect

    /// Only the topmost on-screen, normal-layer window containing both points
    /// is admissible. An overlay or changed recipient is intentionally a hold.
    static func read(physical: CGPoint, logical: CGPoint) -> Self? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        func top(_ point: CGPoint) -> Self? {
            for entry in windows {
                guard let rect = entry[kCGWindowBounds as String] as? NSDictionary,
                      let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary),
                      bounds.contains(point) else { continue }
                guard let layer = entry[kCGWindowLayer as String] as? NSNumber, layer.intValue == 0,
                      let alpha = entry[kCGWindowAlpha as String] as? NSNumber, alpha.doubleValue >= 0.999,
                      let id = entry[kCGWindowNumber as String] as? NSNumber, id.int64Value > 0,
                      let pid = entry[kCGWindowOwnerPID as String] as? NSNumber, pid.int64Value > 0
                else { return nil }
                return Self(windowID: id.int64Value, ownerPID: pid.int64Value, bounds: bounds)
            }
            return nil
        }
        guard let a = top(physical), let b = top(logical),
              a.windowID == b.windowID, a.ownerPID == b.ownerPID, a.bounds == b.bounds else { return nil }
        return a
    }

    /// Match actual local coordinate to a known window geometry convention.
    /// Do not guess if origin or y-axis orientation is unclear; if both
    /// conventions agree at center but differ at the target, hold.
    func correctedLocal(originalGlobal: CGPoint, originalLocal: CGPoint, targetGlobal: CGPoint) -> CGPoint? {
        guard bounds.contains(originalGlobal), bounds.contains(targetGlobal),
              originalLocal.x.isFinite, originalLocal.y.isFinite,
              originalLocal.x >= 0, originalLocal.y >= 0,
              originalLocal.x <= bounds.width, originalLocal.y <= bounds.height else { return nil }
        let candidateX = originalGlobal.x - bounds.minX
        guard abs(candidateX - originalLocal.x) <= 1 else { return nil }
        let top = abs(originalGlobal.y - bounds.minY - originalLocal.y) <= 1
        let bottom = abs(bounds.maxY - originalGlobal.y - originalLocal.y) <= 1
        let yTop = targetGlobal.y - bounds.minY
        let yBottom = bounds.maxY - targetGlobal.y
        guard top || bottom, !(top && bottom && abs(yTop - yBottom) > 1) else { return nil }
        return CGPoint(x: targetGlobal.x - bounds.minX, y: top ? yTop : yBottom)
    }

    /// Verify recipient already recorded on the actual event. Field 51 is
    /// read-only: Apple WebKit pinned CoreGraphicsTestSPI.h. Never stamp IDs.
    func matchesRecipient(_ event: CGEvent) -> Bool {
        guard let field = CGEventField(rawValue: 51) else { return false }
        return event.getIntegerValueField(field) == windowID
            && event.getIntegerValueField(.mouseEventWindowUnderMousePointer) == windowID
            && event.getIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent) == windowID
            && event.getIntegerValueField(.eventTargetUnixProcessID) == ownerPID
    }
}
