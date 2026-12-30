import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import IOKit.hidsystem
import WheelSeeCore

/// Public macOS permission inspection and user-guided System Settings links.
/// Never alters permissions or system settings silently.
public enum PermissionService {
    public static func currentSnapshot(inputMonitoringRequired: Bool = false,
                                       inputMonitoringReady: Bool = false) -> PermissionSnapshot {
        let hidAccess: HIDListenAccess
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: hidAccess = .granted
        case kIOHIDAccessTypeDenied: hidAccess = .denied
        default: hidAccess = .unknown
        }
        return PermissionSnapshot(
            accessibilityGranted: AXIsProcessTrusted(),
            cgListenGranted: CGPreflightListenEventAccess(),
            hidListenAccess: hidAccess, inputMonitoringRequired: inputMonitoringRequired,
            inputMonitoringReady: inputMonitoringReady
        )
    }

    /// Prompts macOS to register the app in System Settings -> Accessibility.
    /// Returns the current trust state immediately.
    @discardableResult
    public static func requestAccessibilityPermissionPrompt() -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Prompts macOS for Input Monitoring access (needed only when nonexclusive HID
    /// observation is required).
    @discardableResult
    public static func requestInputMonitoringPermissionPrompt() -> Bool {
        // Explicit user action only. Ask through the API used by the actual
        // raw mouse observer; avoid issuing two prompts for one interaction.
        if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
            _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        } else if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        return currentSnapshot().inputMonitoringGranted
    }

    public static func openAccessibilitySettings() {
        openSystemSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    public static func openInputMonitoringSettings() {
        openSystemSettingsURL("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    public static func openAccessibilityZoomSettings() {
        openSystemSettingsURL("x-apple.systempreferences:com.apple.preference.universalaccess?Zoom")
    }

    private static func openSystemSettingsURL(_ rawURL: String) {
        guard let url = URL(string: rawURL) else { return }
        NSWorkspace.shared.open(url)
    }
}
