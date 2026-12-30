import AppKit
import SwiftUI
import WheelSeeMacOS

/// AppKit owns the transient setup window so an OS permission-driven relaunch
/// can restore it even before the user opens the menu-bar extra.
@MainActor
final class CalibrationWindowCoordinator: NSObject, NSWindowDelegate {
    private let controller: WheelSeeController
    private let store: SetupResumeStore
    private var window: NSWindow?
    private var terminating = false

    init(controller: WheelSeeController, store: SetupResumeStore = SetupResumeStore()) {
        self.controller = controller
        self.store = store
        super.init()
    }

    @discardableResult
    func resumeIfPending() -> Bool {
        guard store.load() != nil else { return false }
        show()
        return true
    }

    func show() {
        if let window { focus(window); return }
        controller.startServices()
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 800, height: 600)
        let size = NSSize(width: min(500, max(300, screen.width - 32)),
                          height: min(350, max(240, screen.height - 48)))
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "WheelSee Setup"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = NSHostingController(rootView: CalibrationWindowView(
            controller: controller, resumeStore: store, onClose: { [weak self] in self?.window?.close() }
        ))
        win.contentMinSize = NSSize(width: min(420, size.width), height: min(285, size.height))
        win.setContentSize(size)
        win.center()
        window = win
        focus(win)
    }

    func beginTermination() { terminating = true }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !terminating {
            controller.cancelCalibration()
            store.clear()
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        if !terminating { NSApp.setActivationPolicy(.accessory) }
    }

    private func focus(_ win: NSWindow) {
        NSApp.setActivationPolicy(.regular)
        if #available(macOS 14.0, *) { NSApplication.shared.activate() }
        else { NSApplication.shared.activate(ignoringOtherApps: true) }
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
    }
}
