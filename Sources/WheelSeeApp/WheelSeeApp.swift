import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

@main
@MainActor
struct WheelSeeApp: App {
    @StateObject private var controller = WheelSeeController(autoStart: true)

    var body: some Scene {
        MenuBarExtra {
            MenuBarContentView(controller: controller)
                .onAppear {
                    controller.startServices()
                }
        } label: {
            Label {
                Text("WheelSee")
            } icon: {
                MenuBarArtwork.image(for: controller.operationalState)
            }
            .accessibilityLabel("WheelSee: \(controller.operationalState.statusTitle)")
        }
        .menuBarExtraStyle(.window)

        Window("WheelSee Calibration", id: "calibration") {
            CalibrationWindowView(controller: controller)
                .frame(minWidth: 460, minHeight: 460)
                .onAppear {
                    controller.startServices()
                    NSApp.setActivationPolicy(.regular)
                    if #available(macOS 14.0, *) {
                        NSApplication.shared.activate()
                    } else {
                        NSApplication.shared.activate(ignoringOtherApps: true)
                    }
                    DispatchQueue.main.async {
                        if let win = NSApp.windows.first(where: { $0.title == "WheelSee Calibration" }) {
                            win.orderFrontRegardless()
                            win.makeKeyAndOrderFront(nil)
                        }
                    }
                }
                .onDisappear {
                    NSApp.setActivationPolicy(.accessory)
                }
        }
        .windowResizability(.contentSize)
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
        case .permissionRequired, .error, .routeUnqualified, .awaitingCalibration, .deviceUnavailable:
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
