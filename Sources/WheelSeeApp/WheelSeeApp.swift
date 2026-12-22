import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

@main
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
                Image(systemName: menuBarSymbolName)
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

    private var menuBarSymbolName: String {
        switch controller.operationalState {
        case .active:
            return "plus.magnifyingglass"
        case .permissionRequired, .error, .routeUnqualified:
            return "exclamationmark.magnifyingglass"
        default:
            return "magnifyingglass"
        }
    }
}
