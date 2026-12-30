import AppKit
import Combine
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

/// The same accessible, explicit controls appear at the top of the menu and
/// in the launch-time recovery window. No permission is requested on launch.
@MainActor
struct PermissionRecoveryControls: View {
    @ObservedObject var controller: WheelSeeController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if controller.permissions.missingAccessibility {
                Button { controller.repairAccessibility() } label: {
                    Label("Allow Accessibility", systemImage: "hand.raised.fill")
                }.buttonStyle(.borderedProminent)
                .accessibilityHint("Requests access and opens Accessibility in System Settings.")
            }
            if controller.permissions.missingRequiredInputMonitoring || controller.needsVerticalAccess {
                Button { controller.repairInputMonitoring() } label: {
                    Label("Allow Input Monitoring", systemImage: "computermouse.fill")
                }.buttonStyle(.borderedProminent)
                .accessibilityHint("Requests access and opens Input Monitoring in System Settings.")
                if controller.permissions.hidListenAccess == .denied {
                    Text("Mouse-device access is denied for this version.").font(.caption)
                } else if controller.permissions.hidListenAccess == .unknown {
                    Text("Mouse-device access is not confirmed for this version.").font(.caption)
                } else if !controller.permissions.cgListenGranted {
                    Text("Mouse-device access is granted, but scroll-event access is not confirmed.").font(.caption)
                }
            }
            if controller.permissions.missingAccessibility || controller.permissions.missingRequiredInputMonitoring || controller.needsVerticalAccess {
                Text("Already switched on? macOS may still recognise an older build. In the relevant Privacy & Security list, turn WheelSee off and on again. If necessary, remove the old entry and add the current WheelSee.app yourself. Quit and reopen if macOS asks. Your calibration is kept.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Button("Recheck access") { controller.refreshPermissions(userInitiated: true) }
                .buttonStyle(.bordered)
        }
    }
}

@MainActor
private struct PermissionRecoveryWindowView: View {
    @ObservedObject var controller: WheelSeeController
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Restore WheelSee access", systemImage: "lock.shield")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text(controller.statusDescriptionForUI)
                .fixedSize(horizontal: false, vertical: true)
            PermissionRecoveryControls(controller: controller)
            HStack {
                Spacer()
                Button("Later", action: close).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(minWidth: 360, idealWidth: 440)
        .onReceive(controller.$permissions.removeDuplicates()) { _ in
            Task { @MainActor in
                if !controller.needsPermissionRecovery { close() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshPermissions()
        }
    }
}

/// Show once when an already-enabled, saved configuration needs access after
/// launch. Dismissing it does not forget calibration or grant permissions.
@MainActor
final class PermissionRecoveryCoordinator: NSObject, NSWindowDelegate {
    private let controller: WheelSeeController
    private var window: NSWindow?
    private var terminating = false
    init(controller: WheelSeeController) { self.controller = controller; super.init() }
    func showIfNeeded() {
        guard controller.needsPermissionRecovery, window == nil else { return }
        let win = NSWindow(contentRect: .init(x: 0, y: 0, width: 460, height: 350),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "WheelSee Access"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = NSHostingController(rootView: PermissionRecoveryWindowView(
            controller: controller, close: { [weak self] in self?.window?.close() }))
        win.center()
        window = win
        NSApp.setActivationPolicy(.regular)
        if #available(macOS 14.0, *) { NSApplication.shared.activate() }
        else { NSApplication.shared.activate(ignoringOtherApps: true) }
        win.makeKeyAndOrderFront(nil)
    }
    func beginTermination() { terminating = true }
    func windowWillClose(_ notification: Notification) {
        window = nil
        if !terminating { NSApp.setActivationPolicy(.accessory) }
    }
}
