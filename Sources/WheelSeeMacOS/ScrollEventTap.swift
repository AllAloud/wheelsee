import CoreFoundation
import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore

/// Dedicated-runloop active session scroll-wheel CGEventTap.
///
/// Safety guarantees:
/// - Subscribes ONLY to `CGEventType.scrollWheel` (never keyboard events).
/// - Runs on a dedicated CFRunLoop thread; performs zero disk/network/registry I/O
///   in the hot callback.
/// - Snapshots all scroll fields before any writes.
/// - Consumes a scroll event ONLY when classification succeeds AND native zoom
///   construction/posting succeeds (or sub-unit fractional carry is intentionally held).
/// - Fails open immediately on tap disable exhaustion, permission loss, or emit error.
public final class ScrollEventTap: @unchecked Sendable {
    public typealias EventCallback = @Sendable (ScrollEventSnapshot) -> ClassificationDecision
    public typealias DiagnosticObserver = @Sendable (ScrollEventSnapshot) -> Void
    public typealias TapDisabledHandler = @Sendable (UInt64) -> Bool
    public typealias EmitFailureHandler = @Sendable (String) -> Void

    public enum Mode: Sendable {
        case active
        case listenOnly
    }

    private let mode: Mode
    private let zoomAdapter: NativeZoomAdapter
    private let lock = UnfairLock()
    private var machPort: CFMachPort?
    private var runLoop: CFRunLoop?
    private var runLoopSource: CFRunLoopSource?
    private var workerThread: Thread?
    private var running = false
    private var histogram = LatencyHistogram(capacity: 4096)

    private let classifyHandler: EventCallback
    private let diagnosticObserver: DiagnosticObserver?
    private let tapDisabledHandler: TapDisabledHandler
    private let emitFailureHandler: EmitFailureHandler

    public init(
        mode: Mode = .active,
        zoomAdapter: NativeZoomAdapter = NativeZoomAdapter(),
        classifyHandler: @escaping EventCallback,
        diagnosticObserver: DiagnosticObserver? = nil,
        tapDisabledHandler: @escaping TapDisabledHandler,
        emitFailureHandler: @escaping EmitFailureHandler
    ) {
        self.mode = mode
        self.zoomAdapter = zoomAdapter
        self.classifyHandler = classifyHandler
        self.diagnosticObserver = diagnosticObserver
        self.tapDisabledHandler = tapDisabledHandler
        self.emitFailureHandler = emitFailureHandler
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.withLock { running }
    }

    public func latencySummary() -> LatencyHistogram.Summary {
        lock.withLock { histogram.summary() }
    }

    public func resetLatencyHistogram() {
        lock.withLock { histogram.reset() }
    }

    @discardableResult
    public func start() -> Bool {
        let already = lock.withLock { () -> Bool in
            if running { return true }
            running = true
            return false
        }
        if already { return true }

        let ready = DispatchSemaphore(value: 0)
        let created = LockedBox(false)

        let thread = Thread { [weak self] in
            guard let self else {
                ready.signal()
                return
            }

            let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
            let tapOptions: CGEventTapOptions = (self.mode == .listenOnly) ? .listenOnly : .defaultTap
            let userInfo = Unmanaged.passUnretained(self).toOpaque()

            guard let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: tapOptions,
                eventsOfInterest: mask,
                callback: scrollEventTapCallback,
                userInfo: userInfo
            ) else {
                self.lock.withLock { self.running = false }
                created.set(false)
                ready.signal()
                return
            }

            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                CFMachPortInvalidate(port)
                self.lock.withLock { self.running = false }
                created.set(false)
                ready.signal()
                return
            }
            guard let rl = CFRunLoopGetCurrent() else {
                CFMachPortInvalidate(port)
                self.lock.withLock { self.running = false }
                created.set(false)
                ready.signal()
                return
            }
            CFRunLoopAddSource(rl, source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)

            self.lock.withLock {
                self.machPort = port
                self.runLoop = rl
                self.runLoopSource = source
            }

            created.set(true)
            ready.signal()
            CFRunLoopRun()

            CGEvent.tapEnable(tap: port, enable: false)
            CFRunLoopRemoveSource(rl, source, .commonModes)
            CFMachPortInvalidate(port)

            self.lock.withLock {
                self.machPort = nil
                self.runLoop = nil
                self.runLoopSource = nil
                self.workerThread = nil
                self.running = false
            }
        }
        thread.name = "org.allaloud.wheelsee.scroll-tap"
        thread.qualityOfService = QualityOfService.userInteractive
        lock.withLock {
            self.workerThread = thread
        }
        thread.start()
        _ = ready.wait(timeout: .now() + 2.0)
        return created.get()
    }

    public func stop() {
        let (port, rl): (CFMachPort?, CFRunLoop?) = lock.withLock {
            running = false
            return (machPort, runLoop)
        }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
    }

    fileprivate func handleTapEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let nowNs = DispatchTime.now().uptimeNanoseconds
            let allowReenable = tapDisabledHandler(nowNs)
            if allowReenable, let port = lock.withLock({ machPort }) {
                CGEvent.tapEnable(tap: port, enable: true)
            } else {
                stop()
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .scrollWheel else {
            return Unmanaged.passUnretained(event)
        }

        let startNs = DispatchTime.now().uptimeNanoseconds
        let snapshot = Self.snapshotEvent(event, timestampNs: startNs)

        if let diagnosticObserver {
            diagnosticObserver(snapshot)
        }

        if mode == .listenOnly {
            let elapsed = DispatchTime.now().uptimeNanoseconds &- startNs
            lock.withLock { histogram.record(durationNs: elapsed) }
            return Unmanaged.passUnretained(event)
        }

        let decision = classifyHandler(snapshot)
        let result: Unmanaged<CGEvent>?

        switch decision {
        case .passThrough:
            result = Unmanaged.passUnretained(event)

        case .absorbSubUnitCarry:
            result = nil

        case .emitNativeZoom(let delta):
            let emitOutcome = zoomAdapter.emit(delta: delta)
            if emitOutcome.succeeded {
                result = nil
            } else {
                // Fail open: pass original event untouched and disarm immediately.
                emitFailureHandler(emitOutcome.reason ?? "Native zoom emit failed")
                result = Unmanaged.passUnretained(event)
            }
        }

        let elapsed = DispatchTime.now().uptimeNanoseconds &- startNs
        lock.withLock { histogram.record(durationNs: elapsed) }
        return result
    }

    public static func snapshotEvent(_ event: CGEvent, timestampNs: UInt64) -> ScrollEventSnapshot {
        let rawType = ws_cgevent_get_raw_event_type(event)
        let userData = event.getIntegerValueField(.eventSourceUserData)
        let senderID = ws_cgevent_copy_sender_id(event)
        let sourcePID = Int32(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID))
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentumPhase = event.getIntegerValueField(.scrollWheelEventMomentumPhase)

        let flags = event.flags
        var modifiers: ModifierFlags = []
        if flags.contains(.maskShift) { modifiers.insert(.shift) }
        if flags.contains(.maskControl) { modifiers.insert(.control) }
        if flags.contains(.maskAlternate) { modifiers.insert(.option) }
        if flags.contains(.maskCommand) { modifiers.insert(.command) }
        if flags.contains(.maskSecondaryFn) { modifiers.insert(.secondaryFn) }

        return ScrollEventSnapshot(
            timestampNs: timestampNs,
            eventTypeField55: rawType,
            userData: userData,
            senderID: senderID,
            sourceProcessID: sourcePID,
            isContinuous: isContinuous,
            scrollPhase: scrollPhase,
            momentumPhase: momentumPhase,
            modifiers: modifiers,
            lineAxis1: event.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            lineAxis2: event.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            lineAxis3: event.getIntegerValueField(.scrollWheelEventDeltaAxis3),
            pointAxis1: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            pointAxis2: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2),
            pointAxis3: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis3),
            fixedPtAxis1: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1),
            fixedPtAxis2: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2),
            fixedPtAxis3: event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis3)
        )
    }
}

private func scrollEventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else {
        return Unmanaged.passUnretained(event)
    }
    let tap = Unmanaged<ScrollEventTap>.fromOpaque(userInfo).takeUnretainedValue()
    return tap.handleTapEvent(proxy: proxy, type: type, event: event)
}
