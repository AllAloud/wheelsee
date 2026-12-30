import AppKit
import ApplicationServices
import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore

/// Exactly one outstanding request/result, driven by selected raw vertical input.
/// The tap only takes a matching, fresh result; no WindowServer or preference
/// query, pointer lookup, callback waiting or timer runs on the tap thread.
final class VerticalZoomGeometrySampler: @unchecked Sendable {
    struct Reading: Sendable {
        let sample: RawHIDWheelSample
        let sampledAt: UInt64
        let physical: CGPoint
        let geometry: VerticalZoomGeometry

        func target(sample candidate: RawHIDWheelSample, event: CGPoint, now: UInt64) -> CGPoint? {
            guard sample == candidate,
                  VerticalLocationPolicy.isFreshEvent(timestampNs: sampledAt, nowNs: now),
                  VerticalLocationPolicy.isFreshEvent(timestampNs: candidate.timestampNs, nowNs: now),
                  sampledAt >= candidate.timestampNs else { return nil }
            return VerticalLocationPolicy.geometryTarget(event: event, physical: physical, geometry: geometry)
        }
    }

    private struct State {
        var inFlight = false
        var reading: Reading?
        var generation: UInt64 = 0
    }
    private let state = LockedBox(State())
    private let queue = DispatchQueue(label: "org.allaloud.wheelsee.vertical-geometry", qos: .userInitiated)

    func request(_ sample: RawHIDWheelSample) {
        let ticket = state.withLock { value -> UInt64? in
            value.reading = nil
            guard !value.inFlight else { return nil }
            value.inFlight = true
            return value.generation
        }
        guard let ticket else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let reading = Self.read(sample)
            self.state.withLock { value in
                value.inFlight = false
                if value.generation == ticket { value.reading = reading }
            }
        }
    }

    func invalidate() {
        state.withLock { value in
            value.generation &+= 1
            value.reading = nil
        }
    }

    func target(sample: RawHIDWheelSample, event: CGPoint, now: UInt64) -> CGPoint? {
        let reading = state.withLock { value -> Reading? in
            defer { value.reading = nil }
            return value.reading
        }
        return reading?.target(sample: sample, event: event, now: now)
    }

    private static func fullScreenMode() -> Bool {
        // Undocumented preference interpretation, read-only and strictly
        // optional. Missing, boolean, non-integer or nonzero values fail open.
        // Never read or modify any other accessibility setting.
        guard let key = CFPreferencesCopyAppValue("closeViewZoomMode" as CFString,
            "com.apple.universalaccess" as CFString),
            CFGetTypeID(key) == CFNumberGetTypeID(),
            let number = key as? NSNumber else { return false }
        return number.doubleValue == 0
    }

    private static func singleDisplay() -> CGDirectDisplayID? {
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(1, &display, &count) == .success, count == 1,
              CGGetActiveDisplayList(0, nil, &count) == .success, count == 1,
              display == CGMainDisplayID(), CGDisplayIsInMirrorSet(display) == 0 else { return nil }
        return display
    }

    private static func read(_ sample: RawHIDWheelSample) -> Reading? {
        let started = DispatchTime.now().uptimeNanoseconds
        guard VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: started),
              UAZoomEnabled(), fullScreenMode(), let display = singleDisplay() else { return nil }
        let bounds = CGDisplayBounds(display)
        var center1 = CGPoint.zero, center2 = CGPoint.zero
        var factor1 = 0.0, factor2 = 0.0
        guard ws_spi_read_zoom_geometry(&center1, &factor1), let pointer1 = CGEvent(source: nil),
              ws_spi_read_zoom_geometry(&center2, &factor2), let pointer2 = CGEvent(source: nil),
              UAZoomEnabled(), fullScreenMode(), singleDisplay() == display,
              CGDisplayBounds(display) == bounds else { return nil }
        let first = VerticalZoomGeometry(display: bounds, center: center1, factor: factor1)
        let second = VerticalZoomGeometry(display: bounds, center: center2, factor: factor2)
        let physical = pointer2.location
        let appKit = NSEvent.mouseLocation
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= started, now - started <= 8_000_000,
              first.isConsistent(with: second), first.map(physical: pointer1.location) != nil,
              second.map(physical: physical) != nil,
              max(abs(pointer1.location.x - physical.x), abs(pointer1.location.y - physical.y)) <= 2,
              max(abs(pointer2.unflippedLocation.x - appKit.x), abs(pointer2.unflippedLocation.y - appKit.y)) <= 2
        else { return nil }
        return Reading(sample: sample, sampledAt: now, physical: physical, geometry: second)
    }
}
