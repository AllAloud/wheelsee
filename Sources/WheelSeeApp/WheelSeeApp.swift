import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

@MainActor
private enum WheelSeeRuntime {
    static let controller = WheelSeeController(autoStart: true)
    static let calibration = CalibrationWindowCoordinator(controller: controller)
    static let permissionRecovery = PermissionRecoveryCoordinator(controller: controller)
    static let updater = WheelSeeUpdater()
}

@MainActor
final class WheelSeeAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        WheelSeeRuntime.updater.start()
        // The menu is not necessarily opened after a permission-triggered relaunch.
        if !WheelSeeRuntime.calibration.resumeIfPending() {
            WheelSeeRuntime.permissionRecovery.showIfNeeded()
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        WheelSeeRuntime.calibration.beginTermination()
        WheelSeeRuntime.permissionRecovery.beginTermination()
        WheelSeeRuntime.controller.prepareForTermination()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
@MainActor
struct WheelSeeApp: App {
    @NSApplicationDelegateAdaptor(WheelSeeAppDelegate.self) private var appDelegate
    @StateObject private var controller = WheelSeeRuntime.controller

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(controller: controller, updater: WheelSeeRuntime.updater, openCalibration: { WheelSeeRuntime.calibration.show() })
                .onAppear {
                    controller.startServices()
                }
        } label: {
            Label {
                Text("WheelSee")
            } icon: {
                MenuBarArtwork.image(for: controller.needsPermissionRecovery ? .permissionRequired(controller.permissions) : controller.operationalState)
            }
            .accessibilityLabel("WheelSee: \(controller.statusTitleForUI)")
        }
        .menuBarExtraStyle(.window)

    }

}

/// Template artwork from the original WheelSee mark. A raw SwiftPM executable
/// without its app resources retains a usable system-symbol fallback.
@MainActor
private enum MenuBarArtwork {
    private static let active = load("WheelSeeMenuBarActive")
    private static let idle = load("WheelSeeMenuBarIdle")
    private static let attention = load("WheelSeeMenuBarAttention")

    static func image(for state: OperationalState) -> Image {
        let artwork: NSImage?
        let fallback: String
        switch state {
        case .active:
            artwork = active
            fallback = "plus.magnifyingglass"
        case .disabled:
            artwork = idle
            fallback = "magnifyingglass"
        case .permissionRequired, .error, .routeUnqualified, .awaitingCalibration, .deviceUnavailable, .monitoringUnavailable:
            artwork = attention
            fallback = "exclamationmark.magnifyingglass"
        }
        if let artwork {
            return Image(nsImage: artwork).renderingMode(.template)
        }
        return Image(systemName: fallback)
    }

    private static func load(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }
}
