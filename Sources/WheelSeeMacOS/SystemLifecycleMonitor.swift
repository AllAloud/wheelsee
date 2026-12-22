import AppKit
import Foundation
import WheelSeeCore

/// Observes sleep, wake, session switch, and display topology changes so stale
/// device identities are invalidated immediately and WheelSee fails open.
@MainActor
public final class SystemLifecycleMonitor {
    private var workspaceObservers: [NSObjectProtocol] = []
    private var defaultObservers: [NSObjectProtocol] = []

    public init() {}

    deinit {
        // Explicit stop() should be called before deallocation; safe cleanup here too.
    }

    public func start(onInvalidation: @escaping @MainActor (InvalidationReason) -> Void) {
        stop()
        let ws = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in onInvalidation(.systemSleep) }
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in onInvalidation(.systemWake) }
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in onInvalidation(.driverOrTopologyChanged) }
            }
        )
        workspaceObservers.append(
            ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in onInvalidation(.driverOrTopologyChanged) }
            }
        )
        defaultObservers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in onInvalidation(.driverOrTopologyChanged) }
            }
        )
    }

    public func stop() {
        let ws = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            ws.removeObserver(token)
        }
        workspaceObservers.removeAll()

        for token in defaultObservers {
            NotificationCenter.default.removeObserver(token)
        }
        defaultObservers.removeAll()
    }
}
