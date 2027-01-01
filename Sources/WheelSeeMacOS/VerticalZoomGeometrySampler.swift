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
        let useWindowLocation: Bool
        let witness: VerticalWindowWitness?

        func target(sample candidate: RawHIDWheelSample, event: CGPoint, now: UInt64) -> CGPoint? {
            guard sample == candidate,
                  VerticalLocationPolicy.isFreshEvent(timestampNs: sampledAt, nowNs: now),
                  VerticalLocationPolicy.isFreshEvent(timestampNs: candidate.timestampNs, nowNs: now),
                  sampledAt >= candidate.timestampNs else { return nil }
            return VerticalLocationPolicy.geometryTarget(event: event, physical: physical, geometry: geometry)
        }
    }

    // Explicit five-minute, in-memory attended confirmation. Never uses a
    // missing mode as evidence. Known unsupported mode always rejects.
    private struct AttendedTrial: Sendable {
        let deadline: UInt64
        let display: CGDirectDisplayID
        let useWindowLocation: Bool
    }
    private enum ZoomStyle: Equatable { case fullScreen, unavailable, unsupported }
    struct Selection: Sendable {
        let target: CGPoint
        let witness: VerticalWindowWitness?
    }
    private struct State {
        var inFlight = false
        var reading: Reading?
        var generation: UInt64 = 0
        var trial: AttendedTrial?
        var status = "Waiting for verified vertical input."
    }
    private let state = LockedBox(State())
    private let queue = DispatchQueue(label: "org.allaloud.wheelsee.vertical-geometry", qos: .userInitiated)

    var statusText: String {
        let style = Self.zoomStyle()
        return state.withLock {
            if let trial = $0.trial, DispatchTime.now().uptimeNanoseconds >= trial.deadline {
                $0.trial = nil; $0.reading = nil; $0.generation &+= 1
                $0.status = "Attended trial expired. Normal scrolling unchanged."
            }
            if $0.trial == nil && style == .unavailable {
                return "Inactive: Full Screen Zoom mode unavailable. Confirm an attended trial."
            }
            if style == .unsupported { return "Inactive: this Zoom mode is unsupported." }
            return $0.status
        }
    }

    /// Invoked only by the user's explicit "Full Screen Zoom" confirmation.
    /// A currently magnified finite stable single-display geometry is required.
    func startAttendedTrial(useWindowLocation: Bool) -> Bool {
        let style = Self.zoomStyle()
        guard style != .unsupported, UAZoomEnabled(), let display = Self.singleDisplay() else {
            state.withLock { $0.status = "Trial not started: magnify in Full Screen Zoom on one display." }
            return false
        }
        var center = CGPoint.zero
        var factor = 0.0
        guard ws_spi_read_zoom_geometry(&center, &factor), let pointer = CGEvent(source: nil),
              VerticalZoomGeometry(display: CGDisplayBounds(display), center: center, factor: factor)
                .map(physical: pointer.location) != nil else {
            state.withLock { $0.status = "Trial not started: active zoom geometry unavailable." }
            return false
        }
        state.withLock {
            $0.generation &+= 1; $0.reading = nil
            $0.trial = AttendedTrial(deadline: DispatchTime.now().uptimeNanoseconds + 300_000_000_000,
                display: display, useWindowLocation: useWindowLocation)
            $0.status = useWindowLocation
                ? "Five-minute same-window trial: waiting for verified input."
                : "Five-minute Full Screen Zoom trial: waiting for verified input."
        }
        return true
    }

    func request(_ sample: RawHIDWheelSample) {
        let ticket = state.withLock { value -> (UInt64, AttendedTrial?)? in
            value.reading = nil
            if let trial = value.trial, DispatchTime.now().uptimeNanoseconds >= trial.deadline {
                value.trial = nil; value.status = "Attended trial expired. Normal scrolling unchanged."
            }
            guard !value.inFlight else { return nil }
            value.inFlight = true
            return (value.generation, value.trial)
        }
        guard let ticket else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let (reading, status, invalidateTrial) = Self.read(sample, trial: ticket.1)
            self.state.withLock { value in
                value.inFlight = false
                if value.generation == ticket.0 {
                    value.reading = reading; value.status = status
                    if invalidateTrial { value.trial = nil }
                }
            }
        }
    }

    func invalidate() {
        state.withLock { value in
            value.generation &+= 1
            value.reading = nil
            value.trial = nil
            value.status = "Waiting for verified vertical input."
        }
    }

    func target(sample: RawHIDWheelSample, event: CGPoint, now: UInt64) -> Selection? {
        state.withLock { value in
            defer { value.reading = nil }
            guard let reading = value.reading else { return nil }
            if let trial = value.trial, now >= trial.deadline {
                value.trial = nil; value.status = "Attended trial expired. Normal scrolling unchanged."
                return nil
            }
            guard let point = reading.target(sample: sample, event: event, now: now) else {
                value.status = "No correction: stale geometry or pointer mapping uncertain."
                return nil
            }
            if reading.useWindowLocation && reading.witness == nil {
                value.status = "Same-window trial: recipient not independently proven."
                return nil
            }
            value.status = reading.useWindowLocation
                ? "Same-window candidate; delivery still requires verification."
                : "Location candidate; delivery still requires verification."
            return Selection(target: point, witness: reading.witness)
        }
    }

    private static func zoomStyle() -> ZoomStyle {
        // Undocumented preference interpretation, read-only and strictly
        // optional. Missing, boolean, non-integer or nonzero values fail open.
        // Never read or modify any other accessibility setting.
        guard let key = CFPreferencesCopyAppValue("closeViewZoomMode" as CFString,
            "com.apple.universalaccess" as CFString) else { return .unavailable }
        guard CFGetTypeID(key) == CFNumberGetTypeID(),
            let number = key as? NSNumber else { return .unsupported }
        return number.doubleValue == 0 ? .fullScreen : .unsupported
    }

    private static func singleDisplay() -> CGDirectDisplayID? {
        var display: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(1, &display, &count) == .success, count == 1,
              CGGetActiveDisplayList(0, nil, &count) == .success, count == 1,
              display == CGMainDisplayID(), CGDisplayIsInMirrorSet(display) == 0 else { return nil }
        return display
    }

    private static func read(_ sample: RawHIDWheelSample, trial: AttendedTrial?) -> (Reading?, String, Bool) {
        let started = DispatchTime.now().uptimeNanoseconds
        guard VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: started) else {
            return (nil, "No correction: raw sample stale.", false)
        }
        guard UAZoomEnabled(), let display = singleDisplay() else {
            return (nil, "Inactive: native Zoom or single-display context unavailable.", true)
        }
        let style = zoomStyle()
        let attested = trial.map { $0.deadline > started && $0.display == display } ?? false
        guard style != .unsupported, style == .fullScreen || attested else {
            return (nil, "Inactive: Full Screen Zoom mode unavailable or unsupported. Confirm an attended trial.", true)
        }
        let bounds = CGDisplayBounds(display)
        var center1 = CGPoint.zero, center2 = CGPoint.zero
        var factor1 = 0.0, factor2 = 0.0
        guard ws_spi_read_zoom_geometry(&center1, &factor1), let pointer1 = CGEvent(source: nil),
              ws_spi_read_zoom_geometry(&center2, &factor2), let pointer2 = CGEvent(source: nil),
              UAZoomEnabled(), zoomStyle() == style, singleDisplay() == display,
              CGDisplayBounds(display) == bounds else {
            return (nil, "No correction: zoom geometry or context changed.", true)
        }
        let first = VerticalZoomGeometry(display: bounds, center: center1, factor: factor1)
        let second = VerticalZoomGeometry(display: bounds, center: center2, factor: factor2)
        let physical = pointer2.location
        let appKit = NSEvent.mouseLocation
        let now = DispatchTime.now().uptimeNanoseconds
        guard now >= started, now - started <= 8_000_000,
              first.isConsistent(with: second), first.map(physical: pointer1.location) != nil,
              let logical = second.map(physical: physical),
              max(abs(pointer1.location.x - physical.x), abs(pointer1.location.y - physical.y)) <= 2,
              max(abs(pointer2.unflippedLocation.x - appKit.x), abs(pointer2.unflippedLocation.y - appKit.y)) <= 2
        else { return (nil, "No correction: zoom geometry or pointer not stable.", false) }
        let deeper = attested && trial?.useWindowLocation == true
        let witness = deeper ? VerticalWindowWitness.read(physical: physical, logical: logical) : nil
        let sampledAt = DispatchTime.now().uptimeNanoseconds
        guard VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: sampledAt) else {
            return (nil, "No correction: geometry sample missed freshness deadline.", false)
        }
        return (Reading(sample: sample, sampledAt: sampledAt, physical: physical, geometry: second,
            useWindowLocation: deeper, witness: witness), "Geometry sampled; awaiting matched driver input.", false)
    }
}
