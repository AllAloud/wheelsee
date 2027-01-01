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
    // Trial identity includes its generation, exact deadline, display and
    // selected experiment. It may never be transferred to another trial.
    struct AttendedTrial: Sendable, Equatable {
        let generation: UInt64
        let deadline: UInt64
        let display: CGDirectDisplayID
        let useWindowLocation: Bool

        func isLive(at now: UInt64) -> Bool { now < deadline }
    }
    struct Reading: Sendable {
        let sample: RawHIDWheelSample
        let generation: UInt64
        let sampledAt: UInt64
        let physical: CGPoint
        let geometry: VerticalZoomGeometry
        let useWindowLocation: Bool
        let witness: VerticalWindowWitness?
        let trial: AttendedTrial?

        func isFresh(at now: UInt64) -> Bool {
            VerticalLocationPolicy.isFreshEvent(timestampNs: sampledAt, nowNs: now)
                && VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: now)
                && sampledAt >= sample.timestampNs
        }

        func target(sample candidate: RawHIDWheelSample, event: CGPoint, now: UInt64,
                    currentTrial: AttendedTrial? = nil) -> CGPoint? {
            // No ordinary or deeper fallback from a stale/expired attestation.
            guard trial == currentTrial, trial?.isLive(at: now) ?? true,
                  !useWindowLocation || trial?.useWindowLocation == true,
                  sample == candidate, isFresh(at: now) else { return nil }
            return VerticalLocationPolicy.geometryTarget(event: event, physical: physical, geometry: geometry)
        }
    }

    private enum ZoomStyle: Equatable { case fullScreen, unavailable, unsupported }
    struct Selection: Sendable {
        let target: CGPoint
        let witness: VerticalWindowWitness?
        let authorization: Reading
    }
    struct Ticket: Sendable {
        let generation: UInt64
        let trial: AttendedTrial?
    }

    /// Pure state transitions, with an explicit monotonic clock for regression
    /// tests. In-flight reads never outlive the exact generation they started in.
    struct State {
        var inFlight = false
        var reading: Reading?
        var generation: UInt64 = 0
        var trial: AttendedTrial?
        var status = "Waiting for verified vertical input."

        mutating func invalidate(status: String) {
            generation &+= 1
            reading = nil
            trial = nil
            self.status = status
        }

        @discardableResult
        mutating func expireTrial(now: UInt64) -> Bool {
            guard let trial, !trial.isLive(at: now) else { return false }
            invalidate(status: "Attended trial expired. Normal scrolling unchanged.")
            return true
        }

        mutating func beginTrial(deadline: UInt64, display: CGDirectDisplayID, deeper: Bool) {
            invalidate(status: deeper
                ? "Five-minute same-window trial: waiting for verified input."
                : "Five-minute Full Screen Zoom trial: waiting for verified input.")
            trial = AttendedTrial(generation: generation, deadline: deadline,
                display: display, useWindowLocation: deeper)
        }

        mutating func beginRequest(now: UInt64) -> Ticket? {
            reading = nil
            // Do not start an ordinary read from the raw sample which caused
            // expiration; the next physical sample may enter the baseline.
            guard !expireTrial(now: now), !inFlight else { return nil }
            inFlight = true
            return Ticket(generation: generation, trial: trial)
        }

        mutating func complete(_ ticket: Ticket, reading: Reading?, status: String,
                               invalidatedContext: Bool, now: UInt64) {
            inFlight = false
            _ = expireTrial(now: now)
            guard ticket.generation == generation, ticket.trial == trial else { return }
            if invalidatedContext {
                invalidate(status: status)
                return
            }
            self.status = status
            if let reading, reading.generation == ticket.generation,
               reading.trial == ticket.trial, reading.isFresh(at: now) {
                self.reading = reading
            } else {
                self.reading = nil
            }
        }

        mutating func consume(sample: RawHIDWheelSample, event: CGPoint, now: UInt64) -> Selection? {
            defer { reading = nil }
            guard !expireTrial(now: now), let reading, reading.generation == generation else { return nil }
            guard let point = reading.target(sample: sample, event: event, now: now,
                                             currentTrial: trial) else {
                status = "No correction: stale geometry or pointer mapping uncertain."
                return nil
            }
            if reading.useWindowLocation && reading.witness == nil {
                status = "Same-window trial: recipient not independently proven."
                return nil
            }
            status = reading.useWindowLocation
                ? "Same-window candidate; delivery still requires verification."
                : "Location candidate; delivery still requires verification."
            return Selection(target: point, witness: reading.witness, authorization: reading)
        }

        mutating func authorizes(_ reading: Reading, now: UInt64) -> Bool {
            !expireTrial(now: now) && reading.generation == generation && reading.trial == trial
                && (reading.trial?.isLive(at: now) ?? true) && reading.isFresh(at: now)
        }
    }
    private let state = LockedBox(State())
    private let queue = DispatchQueue(label: "org.allaloud.wheelsee.vertical-geometry", qos: .userInitiated)

    var statusText: String {
        let style = Self.zoomStyle()
        return state.withLock {
            _ = $0.expireTrial(now: DispatchTime.now().uptimeNanoseconds)
            if style == .unsupported {
                // Even a previously consumed Selection may still be in its
                // native copy path. Invalidate its authorization as well.
                $0.invalidate(status: "Inactive: this Zoom mode is unsupported.")
                return $0.status
            }
            if $0.trial == nil && style == .unavailable {
                $0.invalidate(status: "Inactive: Full Screen Zoom mode unavailable. Confirm an attended trial.")
                return $0.status
            }
            return $0.status
        }
    }

    /// Invoked only by the user's explicit "Full Screen Zoom" confirmation.
    /// A currently magnified finite stable single-display geometry is required.
    func startAttendedTrial(useWindowLocation: Bool) -> Bool {
        let style = Self.zoomStyle()
        guard style != .unsupported, UAZoomEnabled(), let display = Self.singleDisplay() else {
            state.withLock { $0.invalidate(status: "Trial not started: magnify in Full Screen Zoom on one display.") }
            return false
        }
        var center = CGPoint.zero
        var factor = 0.0
        guard ws_spi_read_zoom_geometry(&center, &factor), let pointer = CGEvent(source: nil),
              VerticalZoomGeometry(display: CGDisplayBounds(display), center: center, factor: factor)
                .map(physical: pointer.location) != nil else {
            state.withLock { $0.invalidate(status: "Trial not started: active zoom geometry unavailable.") }
            return false
        }
        state.withLock {
            $0.beginTrial(deadline: DispatchTime.now().uptimeNanoseconds + 300_000_000_000,
                          display: display, deeper: useWindowLocation)
        }
        return true
    }

    func request(_ sample: RawHIDWheelSample) {
        let ticket = state.withLock { $0.beginRequest(now: DispatchTime.now().uptimeNanoseconds) }
        guard let ticket else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let (reading, status, invalidateTrial) = Self.read(sample, ticket: ticket)
            self.state.withLock {
                $0.complete(ticket, reading: reading, status: status, invalidatedContext: invalidateTrial,
                            now: DispatchTime.now().uptimeNanoseconds)
            }
        }
    }

    func invalidate() {
        state.withLock { $0.invalidate(status: "Waiting for verified vertical input.") }
    }

    func target(sample: RawHIDWheelSample, event: CGPoint, now: UInt64) -> Selection? {
        state.withLock { $0.consume(sample: sample, event: event, now: now) }
    }

    /// Recheck after the native copied-event validation and before returning
    /// an attended correction. Never extends deadline or sample freshness.
    func authorizes(_ reading: Reading) -> Bool {
        state.withLock { $0.authorizes(reading, now: DispatchTime.now().uptimeNanoseconds) }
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

    private static func read(_ sample: RawHIDWheelSample, ticket: Ticket) -> (Reading?, String, Bool) {
        let trial = ticket.trial
        let started = DispatchTime.now().uptimeNanoseconds
        guard VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: started) else {
            return (nil, "No correction: raw sample stale.", false)
        }
        guard UAZoomEnabled(), let display = singleDisplay() else {
            return (nil, "Inactive: native Zoom or single-display context unavailable.", true)
        }
        let style = zoomStyle()
        let attested = trial.map { $0.isLive(at: started) && $0.display == display } ?? false
        // A started trial which is invalid cannot silently become a baseline
        // read, even if the normal mode preference is now available.
        guard trial == nil || attested else {
            return (nil, "No correction: attended trial context expired or changed.", true)
        }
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
        guard trial?.isLive(at: sampledAt) ?? true else {
            return (nil, "Attended trial expired. Normal scrolling unchanged.", true)
        }
        guard VerticalLocationPolicy.isFreshEvent(timestampNs: sample.timestampNs, nowNs: sampledAt) else {
            return (nil, "No correction: geometry sample missed freshness deadline.", false)
        }
        return (Reading(sample: sample, generation: ticket.generation, sampledAt: sampledAt, physical: physical, geometry: second,
            useWindowLocation: deeper, witness: witness, trial: trial), "Geometry sampled; awaiting matched driver input.", false)
    }
}
