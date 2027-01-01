import AppKit
import CoreFoundation
import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore

/// Opt-in, in-memory aggregate only. No event sequences, timestamps, identities,
/// delta values or content are retained. Each active tap generation owns its report.
public struct VerticalLocationProbeCounts: Equatable, Sendable {
    public var near: UInt64 = 0
    public var intermediate: UInt64 = 0
    public var far: UInt64 = 0
    public var staleOrInvalid: UInt64 = 0

    /// Stores only displacement buckets, never a pointer position or event history.
    public mutating func observe(dx: Double, dy: Double, sampleAgeNs: UInt64) {
        guard dx.isFinite, dy.isFinite, sampleAgeNs <= 20_000_000 else {
            staleOrInvalid &+= 1
            return
        }
        let displacement = max(abs(dx), abs(dy))
        if displacement <= 16 { near &+= 1 }
        else if displacement <= 64 { intermediate &+= 1 }
        else { far &+= 1 }
    }
}

public struct ScrollRoutingDiagnostics: Equatable, Sendable {
    public var driverVerticalLocation = VerticalLocationProbeCounts()
    public var otherVerticalLocation = VerticalLocationProbeCounts()
    public var verticalLocationCorrected: UInt64 = 0
    public var verticalWindowCandidates: UInt64 = 0
    public var verticalWindowRejected: UInt64 = 0
    public var backingScroll = BackingScrollProbeCounts()
    public var annotatedScroll = AnnotatedScrollEvidence()
    public var verticalGeometryUnavailable: UInt64 = 0
    public var verticalCompatibilityAttributed: UInt64 = 0
    public var selectedHIDHorizontal: UInt64 = 0
    public var selectedHIDVertical: UInt64 = 0
    public var selectedHIDPPReports: UInt64 = 0
    public var selectedHIDPPRotations: UInt64 = 0
    public var seen: UInt64 = 0
    public var verticalOrMixedOriginal: UInt64 = 0
    public var momentumOriginal: UInt64 = 0
    public var original: UInt64 = 0
    public var horizontalOriginal: UInt64 = 0
    public var consumed: UInt64 = 0
    public var neutralized: UInt64 = 0
    public var zoomPosted: UInt64 = 0
    public var copyFailed: UInt64 = 0
    public var emitFailed: UInt64 = 0
    public var cancelledBeforeRoute: UInt64 = 0
    public var reasons: [PassThroughReason: UInt64] = Dictionary(uniqueKeysWithValues: PassThroughReason.allCases.map { ($0, 0) })
    /// Reasons only for originals carrying a horizontal displacement. This
    /// distinguishes meaningful leak candidates from ordinary vertical traffic.
    public var horizontalOriginalReasons: [PassThroughReason: UInt64] = Dictionary(uniqueKeysWithValues: PassThroughReason.allCases.map { ($0, 0) })
    public var tapDisabledByTimeout: UInt64 = 0
    public var tapDisabledByUserInput: UInt64 = 0
    public var tapReenableIssued: UInt64 = 0
    public var tapRecoveryStopped: UInt64 = 0
}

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
    public enum VerticalCompatibilityDecision: Sendable {
        case notAttributed, geometryUnavailable
        case correctedTarget(CGPoint, @Sendable () -> Bool)
        case correctedWindowTarget(CGPoint, VerticalWindowWitness, @Sendable () -> Bool)
    }
    public typealias VerticalCompatibilityHandler = @Sendable (ScrollEventSnapshot, CGPoint) -> VerticalCompatibilityDecision
    public typealias DiagnosticObserver = @Sendable (ScrollEventSnapshot) -> Void
    public typealias TapDisabledHandler = @Sendable (UInt64) -> Bool
    public typealias EmitFailureHandler = @Sendable (String) -> Void
    public typealias TapRecoveryStoppedHandler = @Sendable () -> Void

    public enum Mode: Sendable {
        case active
        case listenOnly
    }

    private enum LifecycleState: Equatable {
        case stopped
        case starting(UInt64)
        case running(UInt64)

        var isActiveOrStarting: Bool {
            switch self {
            case .stopped: return false
            case .starting, .running: return true
            }
        }

        var isRunning: Bool {
            if case .running = self { return true }
            return false
        }
    }

    fileprivate final class CallbackContext {
        let generation: UInt64
        weak var tap: ScrollEventTap?

        init(generation: UInt64, tap: ScrollEventTap) {
            self.generation = generation
            self.tap = tap
        }
    }

    public let mode: Mode
    private let zoomAdapter: NativeZoomAdapter
    private let lock = UnfairLock()
    private var machPort: CFMachPort?
    private var runLoop: CFRunLoop?
    private var runLoopSource: CFRunLoopSource?
    private var workerThread: Thread?
    private var stoppedSemaphore: DispatchSemaphore?
    private var generation: UInt64 = 0
    private var state: LifecycleState = .stopped
    private var histogram = LatencyHistogram(capacity: 4096)
    private var routingDiagnostics: ScrollRoutingDiagnostics?
    private var routingDiagnosticGeneration: UInt64 = 0
    private var routingDiagnosticDeadlineNs: UInt64 = 0
    private var lastLocationProbeNs: UInt64 = 0
    private var locationProbePending = false
    private let diagnosticDriverPID: Int32?
    /// Test-only hooks to deterministically exercise start/stop/in-flight cancellation races.
    internal var preCreateDelayForTesting: TimeInterval = 0
    internal var postCreateDelayForTesting: TimeInterval = 0
    internal var emitOverrideForTesting: ((NormalizedZoomDelta) -> NativeZoomEmitResult)?

    private let classifyHandler: EventCallback
    private let verticalCompatibilityHandler: VerticalCompatibilityHandler
    private let diagnosticObserver: DiagnosticObserver?
    private let annotatedDiagnosticObserver: (@Sendable (CGEvent) -> Void)?
    private let tapDisabledHandler: TapDisabledHandler
    private let tapRecoveryStoppedHandler: TapRecoveryStoppedHandler
    private let emitFailureHandler: EmitFailureHandler

    public init(
        mode: Mode = .active,
        zoomAdapter: NativeZoomAdapter = NativeZoomAdapter(),
        diagnosticDriverPID: Int32? = nil,
        verticalCompatibilityHandler: @escaping VerticalCompatibilityHandler = { _, _ in .notAttributed },
        classifyHandler: @escaping EventCallback,
        diagnosticObserver: DiagnosticObserver? = nil,
        annotatedDiagnosticObserver: (@Sendable (CGEvent) -> Void)? = nil,
        tapDisabledHandler: @escaping TapDisabledHandler,
        tapRecoveryStoppedHandler: @escaping TapRecoveryStoppedHandler = {},
        emitFailureHandler: @escaping EmitFailureHandler
    ) {
        self.mode = mode
        self.zoomAdapter = zoomAdapter
        self.diagnosticDriverPID = diagnosticDriverPID
        self.classifyHandler = classifyHandler
        self.verticalCompatibilityHandler = verticalCompatibilityHandler
        self.diagnosticObserver = diagnosticObserver
        // The late observer is strictly listen-only, never a second filter.
        self.annotatedDiagnosticObserver = mode == .listenOnly ? annotatedDiagnosticObserver : nil
        self.tapDisabledHandler = tapDisabledHandler
        self.tapRecoveryStoppedHandler = tapRecoveryStoppedHandler
        self.emitFailureHandler = emitFailureHandler
    }

    deinit {
        stop()
    }

    public var isRunning: Bool {
        lock.withLock { state.isRunning }
    }

    public func latencySummary() -> LatencyHistogram.Summary {
        lock.withLock { histogram.summary() }
    }

    public var recordedEventCount: UInt64 {
        lock.withLock { histogram.totalRecorded }
    }

    public func resetLatencyHistogram() {
        lock.withLock { histogram.reset() }
    }

    @discardableResult
    public func start(timeoutSeconds: Double = 2.0) -> Bool {
        let ready = DispatchSemaphore(value: 0)
        let stopped = DispatchSemaphore(value: 0)
        let created = LockedBox(false)

        let startGeneration: UInt64? = lock.withLock {
            if state.isActiveOrStarting { return nil }
            generation &+= 1
            let myGen = generation
            state = .starting(myGen)
            stoppedSemaphore = stopped
            return myGen
        }
        guard let myGen = startGeneration else { return true }

        let preDelay = preCreateDelayForTesting
        let postDelay = postCreateDelayForTesting
        let thread = Thread { [weak self] in
            defer { stopped.signal() }
            guard let self else {
                ready.signal()
                return
            }

            if preDelay > 0 {
                Thread.sleep(forTimeInterval: preDelay)
            }

            // Bail out before creating any OS resources if stop() or timeout already cancelled this generation.
            let stillStartingBeforeCreate = self.lock.withLock { self.state == .starting(myGen) }
            guard stillStartingBeforeCreate else {
                ready.signal()
                return
            }

            let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
            let tapOptions: CGEventTapOptions = (self.mode == .listenOnly) ? .listenOnly : .defaultTap
            let callbackContext = CallbackContext(generation: myGen, tap: self)
            let retainedContext = Unmanaged.passRetained(callbackContext)
            let userInfo = retainedContext.toOpaque()

            guard let port = CGEvent.tapCreate(
                tap: self.annotatedDiagnosticObserver == nil ? .cgSessionEventTap : .cgAnnotatedSessionEventTap,
                place: self.annotatedDiagnosticObserver == nil ? .headInsertEventTap : .tailAppendEventTap,
                options: tapOptions,
                eventsOfInterest: mask,
                callback: scrollEventTapCallback,
                userInfo: userInfo
            ) else {
                retainedContext.release()
                self.lock.withLock {
                    if self.state == .starting(myGen) {
                        self.state = .stopped
                        self.workerThread = nil
                    }
                }
                created.set(false)
                ready.signal()
                return
            }

            // Keep tap disabled until CFRunLoopRun() is genuinely entered and generation is verified.
            CGEvent.tapEnable(tap: port, enable: false)

            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                CFMachPortInvalidate(port)
                retainedContext.release()
                self.lock.withLock {
                    if self.state == .starting(myGen) {
                        self.state = .stopped
                        self.workerThread = nil
                    }
                }
                created.set(false)
                ready.signal()
                return
            }
            guard let rl = CFRunLoopGetCurrent() else {
                CFMachPortInvalidate(port)
                retainedContext.release()
                self.lock.withLock {
                    if self.state == .starting(myGen) {
                        self.state = .stopped
                        self.workerThread = nil
                    }
                }
                created.set(false)
                ready.signal()
                return
            }

            if postDelay > 0 {
                Thread.sleep(forTimeInterval: postDelay)
            }

            // Schedule activation inside the run loop itself, serializing state transition
            // and tap enablement under `lock` so concurrent stop() can never leave a stale tap enabled.
            CFRunLoopAddSource(rl, source, .commonModes)
            CFRunLoopPerformBlock(rl, CFRunLoopMode.commonModes.rawValue) { [weak self] in
                guard let self else {
                    CGEvent.tapEnable(tap: port, enable: false)
                    CFRunLoopStop(rl)
                    ready.signal()
                    return
                }
                let activated = self.lock.withLock { () -> Bool in
                    guard self.state == .starting(myGen) else {
                        CGEvent.tapEnable(tap: port, enable: false)
                        return false
                    }
                    self.state = .running(myGen)
                    CGEvent.tapEnable(tap: port, enable: true)
                    return true
                }
                if activated {
                    created.set(true)
                    ready.signal()
                } else {
                    CFRunLoopStop(rl)
                    created.set(false)
                    ready.signal()
                }
            }

            let registered = self.lock.withLock { () -> Bool in
                guard self.state == .starting(myGen) else {
                    return false
                }
                self.machPort = port
                self.runLoop = rl
                self.runLoopSource = source
                return true
            }
            guard registered else {
                CFRunLoopRemoveSource(rl, source, .commonModes)
                CFMachPortInvalidate(port)
                retainedContext.release()
                created.set(false)
                ready.signal()
                return
            }

            CFRunLoopWakeUp(rl)
            CFRunLoopRun()

            CGEvent.tapEnable(tap: port, enable: false)
            CFRunLoopRemoveSource(rl, source, .commonModes)
            CFMachPortInvalidate(port)
            retainedContext.release()

            self.lock.withLock {
                if self.generation == myGen {
                    self.machPort = nil
                    self.runLoop = nil
                    self.runLoopSource = nil
                    self.workerThread = nil
                    self.state = .stopped
                }
            }
        }
        thread.name = "org.allaloud.wheelsee.scroll-tap"
        thread.qualityOfService = QualityOfService.userInteractive
        lock.withLock {
            if self.generation == myGen {
                self.workerThread = thread
            }
        }
        thread.start()

        let waitResult = ready.wait(timeout: .now() + max(0.01, timeoutSeconds))
        if waitResult == .timedOut {
            // Cancel ONLY this generation so a timeout never clobbers a newer overlapping start.
            cancelGeneration(myGen)
            return false
        }
        return created.get()
    }

    private func cancelGeneration(_ targetGen: UInt64) {
        let (rl, stopped, worker): (CFRunLoop?, DispatchSemaphore?, Thread?) = lock.withLock {
            guard generation == targetGen else {
                return (nil, nil, nil)
            }
            generation &+= 1
            state = .stopped
            if let port = machPort {
                CGEvent.tapEnable(tap: port, enable: false)
            }
            let currentRL = runLoop
            let currentStopped = stoppedSemaphore
            let currentWorker = workerThread
            machPort = nil
            runLoop = nil
            runLoopSource = nil
            return (currentRL, currentStopped, currentWorker)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
        if let stopped, Thread.current !== worker {
            _ = stopped.wait(timeout: .now() + 1.0)
        }
    }

    public func stop() {
        let (rl, stopped, worker): (CFRunLoop?, DispatchSemaphore?, Thread?) = lock.withLock {
            generation &+= 1
            state = .stopped
            if let port = machPort {
                CGEvent.tapEnable(tap: port, enable: false)
            }
            let currentRL = runLoop
            let currentStopped = stoppedSemaphore
            let currentWorker = workerThread
            machPort = nil
            runLoop = nil
            runLoopSource = nil
            return (currentRL, currentStopped, currentWorker)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
        // Wait for the worker thread to exit and invalidate its mach port so rapid
        // stop/start cycles never overlap or leave stale callbacks running.
        // Avoid self-deadlock if stop() is invoked from within handleTapEvent on the tap thread.
        if let stopped, Thread.current !== worker {
            _ = stopped.wait(timeout: .now() + 1.0)
        }
    }

    public func beginRoutingDiagnostics(deadlineNs: UInt64 = UInt64.max) {
        lock.withLock {
            routingDiagnosticGeneration &+= 1
            lastLocationProbeNs = 0
            locationProbePending = false
            routingDiagnostics = ScrollRoutingDiagnostics()
            routingDiagnosticDeadlineNs = deadlineNs
        }
    }

    public func endRoutingDiagnostics() -> ScrollRoutingDiagnostics? {
        lock.withLock {
            defer {
                routingDiagnosticGeneration &+= 1
                locationProbePending = false
                routingDiagnostics = nil
                routingDiagnosticDeadlineNs = 0
            }
            return routingDiagnostics
        }
    }

    /// Caller holds lock. Expiry retains the report without recording more input.
    private var diagnosticsRecording: Bool {
        routingDiagnostics != nil && DispatchTime.now().uptimeNanoseconds < routingDiagnosticDeadlineNs
    }

    /// Read-only opt-in probe: sample one fresh non-momentum vertical event per
    /// 100 ms, compare its AppKit-compatible location to the current pointer on
    /// the main actor. No synchronous window/AX queries, event mutation or repost.
    private func sampleVerticalLocation(_ event: CGEvent, _ snapshot: ScrollEventSnapshot) {
        guard snapshot.hasNonZeroVerticalAxis, !snapshot.hasNonZeroHorizontalAxis,
              !snapshot.hasNonZeroTertiaryAxis, snapshot.momentumPhase == 0, snapshot.scrollPhase == 0 || snapshot.scrollPhase == 1,
              !snapshot.modifiers.hasBlockingModifier,
              snapshot.userData != WheelSeeEventConstants.originMarker,
              snapshot.eventTypeField55 != WheelSeeEventConstants.nativeZoomEventType else { return }
        let ticket = lock.withLock { () -> UInt64? in
            guard diagnosticsRecording, !locationProbePending,
                  lastLocationProbeNs == 0 || (snapshot.timestampNs >= lastLocationProbeNs
                      && snapshot.timestampNs - lastLocationProbeNs >= 100_000_000) else { return nil }
            locationProbePending = true
            lastLocationProbeNs = snapshot.timestampNs
            return routingDiagnosticGeneration
        }
        guard let ticket else { return }
        // CGEvent.unflippedLocation uses AppKit's lower-left global coordinate
        // convention (one-point origin rounding is immaterial to the buckets).
        let atEvent = event.unflippedLocation
        let sampleTime = snapshot.timestampNs
        let driver = snapshot.sourceProcessID > 0 && snapshot.sourceProcessID == diagnosticDriverPID
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let pointer = NSEvent.mouseLocation
            let now = DispatchTime.now().uptimeNanoseconds
            let age = now >= sampleTime ? now - sampleTime : UInt64.max
            self.lock.withLock {
                guard self.routingDiagnosticGeneration == ticket, self.diagnosticsRecording else { return }
                self.locationProbePending = false
                if driver {
                    self.routingDiagnostics?.driverVerticalLocation.observe(dx: Double(pointer.x - atEvent.x), dy: Double(pointer.y - atEvent.y), sampleAgeNs: age)
                } else {
                    self.routingDiagnostics?.otherVerticalLocation.observe(dx: Double(pointer.x - atEvent.x), dy: Double(pointer.y - atEvent.y), sampleAgeNs: age)
                }
            }
        }
    }

    private enum RouteOutcome {
        case original, consumed, neutralized, verticalCorrected, copyFailed, emitFailed, cancelled
    }

    private func recordRoute(_ snapshot: ScrollEventSnapshot, _ outcome: RouteOutcome,
                             reason: PassThroughReason? = nil, posted: Bool = false) {
        lock.withLock {
            guard diagnosticsRecording else { return }
            routingDiagnostics?.seen &+= 1
            if posted { routingDiagnostics?.zoomPosted &+= 1 }
            switch outcome {
            case .consumed: routingDiagnostics?.consumed &+= 1
            case .neutralized: routingDiagnostics?.neutralized &+= 1
            case .verticalCorrected: routingDiagnostics?.verticalLocationCorrected &+= 1
            default:
                routingDiagnostics?.original &+= 1
                if snapshot.hasNonZeroHorizontalAxis { routingDiagnostics?.horizontalOriginal &+= 1 }
                if snapshot.hasNonZeroVerticalOrTertiaryAxis { routingDiagnostics?.verticalOrMixedOriginal &+= 1 }
                if snapshot.momentumPhase != 0 { routingDiagnostics?.momentumOriginal &+= 1 }
                switch outcome {
                case .copyFailed: routingDiagnostics?.copyFailed &+= 1
                case .emitFailed: routingDiagnostics?.emitFailed &+= 1
                case .cancelled: routingDiagnostics?.cancelledBeforeRoute &+= 1
                default: break
                }
            }
            if let reason {
                routingDiagnostics?.reasons[reason, default: 0] &+= 1
                if snapshot.hasNonZeroHorizontalAxis {
                    routingDiagnostics?.horizontalOriginalReasons[reason, default: 0] &+= 1
                }
            }
        }
    }

    internal var currentGenerationForTesting: UInt64 {
        lock.withLock { generation }
    }

    internal func isCurrentRunningGeneration(_ candidateGeneration: UInt64) -> Bool {
        lock.withLock { state == .running(candidateGeneration) }
    }

    internal func forceRunningStateForTesting(generation testGen: UInt64) {
        lock.withLock {
            self.generation = testGen
            self.state = .running(testGen)
        }
    }

    internal func handleTapEvent(
        generation eventGeneration: UInt64,
        proxy: CGEventTapProxy?,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // Fail open immediately if this tap is stopping, stopped, or belongs to a stale generation.
        guard isCurrentRunningGeneration(eventGeneration) else {
            return Unmanaged.passUnretained(event)
        }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            let nowNs = DispatchTime.now().uptimeNanoseconds
            lock.withLock {
                guard diagnosticsRecording else { return }
                if type == .tapDisabledByTimeout {
                    routingDiagnostics?.tapDisabledByTimeout &+= 1
                } else {
                    routingDiagnostics?.tapDisabledByUserInput &+= 1
                }
            }
            let allowReenable = tapDisabledHandler(nowNs)
            let reenabled: Bool = lock.withLock {
                guard allowReenable, state == .running(eventGeneration), let port = machPort else {
                    if diagnosticsRecording { routingDiagnostics?.tapRecoveryStopped &+= 1 }
                    return false
                }
                CGEvent.tapEnable(tap: port, enable: true)
                if diagnosticsRecording { routingDiagnostics?.tapReenableIssued &+= 1 }
                return true
            }
            if !reenabled {
                cancelGeneration(eventGeneration)
                // The controller previously scheduled its stop notification
                // before the callback recorded the recovery result. Notify it
                // afterward, only for the same policy-denied recovery path.
                if !allowReenable { tapRecoveryStoppedHandler() }
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .scrollWheel else {
            return Unmanaged.passUnretained(event)
        }

        if let annotatedDiagnosticObserver {
            // No private field readback, classifier snapshot, or output path.
            annotatedDiagnosticObserver(event)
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

        // Belt-and-braces protection at the OS boundary: even if an adapter or
        // injected classifier misbehaves, never transform a mixed/vertical event.
        guard !snapshot.hasNonZeroVerticalOrTertiaryAxis else {
            sampleVerticalLocation(event, snapshot)
            // Separate opt-in route. Never mutate or repost the original, and
            // do not touch momentum, mixed input or uncertain attribution.
            if Self.isFreshPureVertical(snapshot),
               VerticalLocationPolicy.isFreshEvent(timestampNs: event.timestamp, nowNs: startNs) {
                switch verticalCompatibilityHandler(snapshot, event.location) {
                case .notAttributed: break
                case .geometryUnavailable:
                    lock.withLock {
                        guard diagnosticsRecording else { return }
                        routingDiagnostics?.verticalCompatibilityAttributed &+= 1
                        routingDiagnostics?.verticalGeometryUnavailable &+= 1
                    }
                case .correctedWindowTarget(let target, let witness, let isAuthorized):
                    lock.withLock {
                        guard diagnosticsRecording else { return }
                        routingDiagnostics?.verticalCompatibilityAttributed &+= 1
                        routingDiagnostics?.verticalWindowCandidates &+= 1
                    }
                    if isAuthorized(),
                       let corrected = Self.correctedVerticalWindowEvent(event, snapshot: snapshot,
                        target: target, witness: witness), isCurrentRunningGeneration(eventGeneration),
                       VerticalLocationPolicy.isFreshEvent(timestampNs: event.timestamp, nowNs: DispatchTime.now().uptimeNanoseconds),
                       isAuthorized() {
                        recordRoute(snapshot, .verticalCorrected)
                        return Unmanaged.passRetained(corrected)
                    }
                    lock.withLock { if diagnosticsRecording { routingDiagnostics?.verticalWindowRejected &+= 1 } }
                case .correctedTarget(let target, let isAuthorized):
                    lock.withLock { if diagnosticsRecording { routingDiagnostics?.verticalCompatibilityAttributed &+= 1 } }
                    if isAuthorized(),
                       let corrected = Self.correctedVerticalLocationEvent(event, snapshot: snapshot, target: target),
                       isCurrentRunningGeneration(eventGeneration),
                       VerticalLocationPolicy.isFreshEvent(timestampNs: event.timestamp, nowNs: DispatchTime.now().uptimeNanoseconds),
                       isAuthorized() {
                        recordRoute(snapshot, .verticalCorrected)
                        return Unmanaged.passRetained(corrected)
                    }
                }
            }
            recordRoute(snapshot, .original, reason: .verticalOrMixedAxis)
            return Unmanaged.passUnretained(event)
        }
        // Preserve momentum at the OS boundary even if an injected or future
        // classifier mistakenly admits it. Never synthesize cancellation.
        guard snapshot.momentumPhase == 0 else {
            recordRoute(snapshot, .original, reason: .trackpadOrMomentumPhase)
            return Unmanaged.passUnretained(event)
        }

        let decision = classifyHandler(snapshot)

        // A positively attributed Options+ scroll can carry a native scroll
        // gesture phase. Preserve its phase metadata for the downstream event
        // stream, but zero the selected horizontal displacement rather than
        // swallowing a begin/change/end envelope. Ordinary phaseless wheel
        // events may still be consumed; unrelated events are untouched.
        let shouldPreservePhase = snapshot.scrollPhase != 0
        var neutralPhaseEvent: CGEvent?
        switch decision {
        case .passThrough: break
        case .absorbSubUnitCarry, .emitNativeZoom:
            if shouldPreservePhase {
                let probe = lock.withLock { diagnosticsRecording ? routingDiagnosticGeneration : nil }
                let backingBefore = probe == nil ? nil : BackingScrollReading(event: event)
                guard let copy = Self.neutralizedHorizontalPhaseEvent(event, snapshot: snapshot) else {
                    recordRoute(snapshot, .copyFailed)
                    return Unmanaged.passUnretained(event)
                }
                neutralPhaseEvent = copy
                if let probe, let backingBefore {
                    let originalAfter = BackingScrollReading(event: event)
                    let copyAfter = BackingScrollReading(event: copy)
                    let same = BackingScrollReading.sameBackingObject(original: event, copy: copy)
                    lock.withLock {
                        guard routingDiagnosticGeneration == probe, diagnosticsRecording else { return }
                        routingDiagnostics?.backingScroll.observe(before: backingBefore,
                            originalAfter: originalAfter, copyAfter: copyAfter, sameObject: same)
                    }
                }
            }
        }

        // Atomically serialize the final generation-owned side effect (emit or absorb) with
        // stop()/cancelGeneration() under `lock`: either the event is emitted AND consumed
        // while this generation is still active, or it is neither emitted nor consumed.
        let result: Unmanaged<CGEvent>?
        var emitFailureReason: String?

        switch decision {
        case .passThrough(let reason):
            result = Unmanaged.passUnretained(event)
            recordRoute(snapshot, .original, reason: reason)

        case .absorbSubUnitCarry:
            let stillActive = lock.withLock { state == .running(eventGeneration) }
            result = stillActive ? neutralPhaseEvent.map { Unmanaged.passRetained($0) } : Unmanaged.passUnretained(event)
            recordRoute(snapshot, stillActive ? (neutralPhaseEvent == nil ? .consumed : .neutralized) : .cancelled)

        case .emitNativeZoom(let delta):
            let outcome: NativeZoomEmitResult? = lock.withLock {
                guard state == .running(eventGeneration) else {
                    return nil
                }
                return emitOverrideForTesting?(delta) ?? zoomAdapter.emit(delta: delta)
            }
            if let outcome {
                if outcome.succeeded {
                    result = neutralPhaseEvent.map { Unmanaged.passRetained($0) }
                    recordRoute(snapshot, neutralPhaseEvent == nil ? .consumed : .neutralized, posted: true)
                } else {
                    emitFailureReason = outcome.reason ?? "Native zoom emit failed"
                    result = Unmanaged.passUnretained(event)
                    recordRoute(snapshot, .emitFailed)
                }
            } else {
                // Cancelled before emit: neither post nor consume.
                result = Unmanaged.passUnretained(event)
                recordRoute(snapshot, .cancelled)
            }
        }

        if let reason = emitFailureReason {
            emitFailureHandler(reason)
        }

        let elapsed = DispatchTime.now().uptimeNanoseconds &- startNs
        lock.withLock { histogram.record(durationNs: elapsed) }
        return result
    }

    internal static func isFreshPureVertical(_ s: ScrollEventSnapshot) -> Bool {
        s.hasNonZeroVerticalAxis && !s.hasNonZeroHorizontalAxis && !s.hasNonZeroTertiaryAxis
            && s.fixedPtAxis1.isFinite && s.fixedPtAxis2.isFinite && s.fixedPtAxis3.isFinite
            && !s.modifiers.hasBlockingModifier && s.momentumPhase == 0
            && (s.scrollPhase == 0 || s.scrollPhase == 1)
            && s.userData != WheelSeeEventConstants.originMarker
            && s.eventTypeField55 != WheelSeeEventConstants.nativeZoomEventType
            && s.eventTypeField55 != WheelSeeEventConstants.gestureEventType
    }

    /// Separate pure in-memory native copy check. Preserve every captured scroll
    /// field, sender/source, flags, timestamp and event type. Only the location
    /// may change, and failure returns nil so the original passes unchanged.
    internal static func correctedVerticalLocationEvent(_ event: CGEvent, snapshot: ScrollEventSnapshot,
                                                        target: CGPoint) -> CGEvent? {
        guard isFreshPureVertical(snapshot), target.x.isFinite, target.y.isFinite,
              let copy = event.copy() else { return nil }
        let before = snapshotEvent(event, timestampNs: snapshot.timestampNs)
        guard isFreshPureVertical(before) else { return nil }
        copy.location = target
        let after = snapshotEvent(copy, timestampNs: snapshot.timestampNs)
        guard after == before, copy.timestamp == event.timestamp, copy.flags == event.flags,
              copy.type == event.type, copy.location == target else { return nil }
        return copy
    }

    /// Same already-annotated recipient only. Public global setter resets
    /// the window-local location; private setter is applied last to our copy.
    /// Never repost, never write window/PID routing fields or alter momentum.
    internal static func correctedVerticalWindowEvent(_ event: CGEvent, snapshot: ScrollEventSnapshot,
        target: CGPoint, witness: VerticalWindowWitness) -> CGEvent? {
        guard witness.matchesRecipient(event) else { return nil }
        var beforeLocal = CGPoint.zero
        guard ws_spi_read_window_location(event, &beforeLocal),
              let local = witness.correctedLocal(originalGlobal: event.location,
                  originalLocal: beforeLocal, targetGlobal: target),
              let copy = correctedVerticalLocationEvent(event, snapshot: snapshot, target: target),
              witness.matchesRecipient(copy), ws_spi_set_window_location(copy, local),
              witness.matchesRecipient(copy), copy.location == target,
              snapshotEvent(copy, timestampNs: snapshot.timestampNs) == snapshot,
              copy.timestamp == event.timestamp, copy.flags == event.flags, copy.type == event.type else { return nil }
        var afterLocal = CGPoint.zero
        guard ws_spi_read_window_location(event, &afterLocal), afterLocal == beforeLocal else { return nil }
        return copy
    }

    /// Create a zero-displacement copy while retaining original scroll phase,
    /// sender, source and timing metadata. Only the verified wheel axis is
    /// neutralized. The original event is never mutated.
    internal static func neutralizedHorizontalPhaseEvent(
        _ event: CGEvent, snapshot: ScrollEventSnapshot
    ) -> CGEvent? {
        guard snapshot.senderID == 0,
              snapshot.isContinuous,
              [1, 2, 4].contains(snapshot.scrollPhase),
              snapshot.momentumPhase == 0,
              !snapshot.modifiers.hasBlockingModifier,
              !snapshot.hasNonZeroVerticalOrTertiaryAxis,
              snapshot.hasNonZeroHorizontalAxis,
              let copy = event.copy() else { return nil }
        copy.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 0)
        copy.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
        let verified = snapshotEvent(copy, timestampNs: snapshot.timestampNs)
        guard !verified.hasNonZeroHorizontalAxis,
              !verified.hasNonZeroVerticalOrTertiaryAxis,
              verified.scrollPhase == snapshot.scrollPhase,
              verified.momentumPhase == snapshot.momentumPhase,
              verified.senderID == snapshot.senderID,
              verified.sourceProcessID == Int32(truncatingIfNeeded: event.getIntegerValueField(.eventSourceUnixProcessID)),
              verified.isContinuous == snapshot.isContinuous,
              copy.timestamp == event.timestamp,
              copy.flags == event.flags,
              copy.location == event.location else { return nil }
        return copy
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
    let ctx = Unmanaged<ScrollEventTap.CallbackContext>.fromOpaque(userInfo).takeUnretainedValue()
    guard let tap = ctx.tap else {
        return Unmanaged.passUnretained(event)
    }
    return tap.handleTapEvent(generation: ctx.generation, proxy: proxy, type: type, event: event)
}
