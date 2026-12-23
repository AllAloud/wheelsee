import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

struct MenuBarContentView: View {
    @ObservedObject var controller: WheelSeeController
    @Environment(\.openWindow) private var openWindow
    @State private var showSetupGuide = false

    private var eligibleMice: [DeviceFingerprint] {
        controller.connectedDevices.filter { !$0.isBuiltInOrTrackpad }
    }

    private var selectedDevice: DeviceFingerprint? {
        if let key = controller.preferences.selectedDeviceKey {
            return eligibleMice.first { $0.localSelectionKey == key }
        }
        return eligibleMice.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            statusHeader

            Divider()

            primaryControls

            Divider()

            deviceSection

            Divider()

            tuningSection

            Divider()

            setupGuideSection

            Divider()

            footerActions
        }
        .padding(14)
        .frame(width: 340)
    }

    private var statusHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                Text("WheelSee — \(controller.operationalState.statusTitle)")
                    .font(.headline)
                Spacer()
                Text("v\(WheelSeeConstants.marketingVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(controller.operationalState.statusDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("WheelSee status: \(controller.operationalState.statusTitle). \(controller.operationalState.statusDescription)")
    }

    private var primaryControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(
                "Enable Thumbwheel Zoom",
                isOn: Binding(
                    get: { controller.preferences.isEnabled },
                    set: { controller.setEnabled($0) }
                )
            )
            .disabled((controller.activeCalibration == nil && controller.preferences.autoRebindCalibration == nil) || !controller.permissions.accessibilityGranted)
            .accessibilityHint(
                controller.activeCalibration == nil
                    ? "Calibrate a selected mouse before enabling thumbwheel zoom."
                    : "Turns native thumbwheel zoom on or off."
            )

            if controller.operationalState.isActive {
                Button(role: .destructive) {
                    controller.disableImmediately()
                } label: {
                    Label("Disable Immediately (Pass Through)", systemImage: "hand.raised.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Immediately stops all scroll interception and restores normal horizontal scrolling.")
            }

            if !controller.permissions.accessibilityGranted {
                HStack(spacing: 8) {
                    Button("Request Accessibility") {
                        _ = PermissionService.requestAccessibilityPermissionPrompt()
                        controller.refreshPermissions()
                    }
                    Button("Open Settings") {
                        PermissionService.openAccessibilitySettings()
                    }
                }
                .font(.caption)
            }
        }
    }

    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Selected Mouse")
                .font(.subheadline)
                .fontWeight(.semibold)

            if eligibleMice.isEmpty {
                Text("No external mouse detected yet. Connect your mouse over Bluetooth or Logi Bolt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Picker(
                    "Mouse",
                    selection: Binding<String>(
                        get: {
                            controller.preferences.selectedDeviceKey
                                ?? eligibleMice.first?.localSelectionKey
                                ?? ""
                        },
                        set: { newKey in
                            if let dev = eligibleMice.first(where: { $0.localSelectionKey == newKey }) {
                                controller.selectDevice(dev)
                            }
                        }
                    )
                ) {
                    ForEach(eligibleMice) { dev in
                        Text(dev.displayName).tag(dev.localSelectionKey)
                    }
                }
                .labelsHidden()
                .accessibilityLabel("Select physical mouse")
            }

            if let cal = controller.activeCalibration {
                HStack {
                    Text("Calibrated: \(cal.displayName) (\(cal.attributionMode.displayName), \(controller.preferences.postDestination.displayName))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear") {
                        controller.resetCalibration()
                    }
                    .font(.caption2)
                    .accessibilityLabel("Clear calibration")
                    .accessibilityHint("Clears the current mouse calibration and returns WheelSee to pass-through mode.")
                }
                if cal.attributionMode.isExperimental {
                    Text("Experimental vendor-report correlation active: cannot guarantee isolation from unrelated vendor traffic or other synthetic horizontal scroll sources.")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Not calibrated for this session. All scrolling passes through unchanged.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                if let dev = selectedDevice {
                    controller.selectDevice(dev)
                }
                NSApp.setActivationPolicy(.regular)
                if #available(macOS 14.0, *) {
                    NSApplication.shared.activate()
                } else {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                }
                openWindow(id: "calibration")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    if let win = NSApp.windows.first(where: { $0.title == "WheelSee Calibration" }) {
                        win.orderFrontRegardless()
                        win.makeKeyAndOrderFront(nil)
                    }
                }
            } label: {
                Label("Calibrate Selected Mouse…", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(eligibleMice.isEmpty)
            .accessibilityHint("Opens the attended calibration window to verify your thumbwheel and native zoom.")
        }
    }

    private var tuningSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker(
                "Zoom Direction",
                selection: Binding<ZoomDirection>(
                    get: { controller.preferences.direction },
                    set: { controller.setDirection($0) }
                )
            ) {
                ForEach(ZoomDirection.allCases, id: \.self) { dir in
                    Text(dir.displayName).tag(dir)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityLabel("Zoom direction")

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Sensitivity")
                        .font(.subheadline)
                    Spacer()
                    Text(String(format: "%.2fx", controller.preferences.sensitivity))
                        .font(.caption)
                        .monospacedDigit()
                }
                Slider(
                    value: Binding(
                        get: { controller.preferences.sensitivity },
                        set: { controller.setSensitivity($0) }
                    ),
                    in: DeltaNormalizer.minSensitivity...DeltaNormalizer.maxSensitivity,
                    step: 0.05
                )
                .accessibilityLabel("Zoom sensitivity")
                .accessibilityValue(String(format: "%.2f times", controller.preferences.sensitivity))
            }

            Toggle(
                "Launch at Login",
                isOn: Binding(
                    get: { controller.preferences.launchAtLogin },
                    set: { controller.setLaunchAtLogin($0) }
                )
            )
            .accessibilityHint("Optionally starts WheelSee when you sign in to macOS.")

            if let err = controller.lastLoginItemError {
                Text("Login item error: \(err)")
                    .font(.caption2)
                    .foregroundStyle(.red)
            }
        }
    }

    private var setupGuideSection: some View {
        DisclosureGroup("Setup Guide & Session Diagnostics", isExpanded: $showSetupGuide) {
            VStack(alignment: .leading, spacing: 6) {
                Text("1. In macOS System Settings → Accessibility → Zoom, enable \"Use scroll gesture with modifier keys to zoom\". WheelSee does not modify your macOS Zoom settings.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("2. In your mouse software (Logi Options+ or OpenLogi, if used), keep the thumbwheel mapped to Horizontal Scroll.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                Toggle(
                    "Experimental Logi Options+ Correlation",
                    isOn: Binding(
                        get: { controller.preferences.allowExperimentalVendorCorrelation },
                        set: { controller.setAllowExperimentalVendorCorrelation($0) }
                    )
                )
                .font(.caption2)
                .accessibilityHint("Opt-in experimental route for Logi Options+ when hardware sender IDs are stripped. Off by default.")

                Text("Off by default (fail open). When Logi Options+ strips hardware sender IDs, passive vendor reports cannot positively exclude unrelated vendor traffic or other synthetic horizontal scroll sources.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    Button("Open Zoom Settings") {
                        PermissionService.openAccessibilityZoomSettings()
                    }
                    Button("Input Monitoring") {
                        PermissionService.openInputMonitoringSettings()
                    }
                }
                .font(.caption2)

                Text(String(
                    format: "Seen: %llu | Zoomed: %llu | Passed: %llu\nCallback p50/p95/p99: %.3f/%.3f/%.3f ms (n=%llu)",
                    controller.counters.totalSeen,
                    controller.counters.emittedZoom,
                    controller.counters.passedThrough,
                    controller.latencySummary.p50Ms,
                    controller.latencySummary.p95Ms,
                    controller.latencySummary.p99Ms,
                    controller.latencySummary.totalRecorded
                ))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(
                    "Session statistics: \(controller.counters.totalSeen) events seen, \(controller.counters.emittedZoom) zoomed, \(controller.counters.passedThrough) passed through, p95 latency \(String(format: "%.3f", controller.latencySummary.p95Ms)) milliseconds."
                )
            }
            .padding(.top, 4)
        }
        .font(.caption)
    }

    private var footerActions: some View {
        HStack {
            Button("Refresh") {
                controller.refreshPermissions()
            }
            .font(.caption)

            Spacer()

            Button("Quit WheelSee") {
                controller.stopAllAndQuit()
            }
            .keyboardShortcut("q", modifiers: [.command])
            .accessibilityHint("Stops WheelSee immediately and restores normal mouse behavior.")
        }
    }

    private var statusColor: Color {
        switch controller.operationalState {
        case .active:
            return .green
        case .disabled, .awaitingCalibration:
            return .secondary
        case .permissionRequired, .deviceUnavailable:
            return .orange
        case .routeUnqualified, .error:
            return .red
        }
    }
}
