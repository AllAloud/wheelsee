import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

/// One task at a time. Full-size controls and plain text convey every change
/// independently of color, icons, or animation.
struct CalibrationWindowView: View {
    @ObservedObject var controller: WheelSeeController
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: Step = .chooseMouse
    @State private var selectedRegistryID: UInt64?
    @State private var completed = false

    private enum Step: Int, CaseIterable {
        case chooseMouse, accessibility, inputMonitoring, nativeZoom, rollWheel, tryZoom, done

        var title: String {
            switch self {
            case .chooseMouse: return "Choose your mouse"
            case .accessibility: return "Allow WheelSee"
            case .inputMonitoring: return "Connect the thumbwheel"
            case .nativeZoom: return "Set up Mac Zoom"
            case .rollWheel: return "Give the wheel a turn"
            case .tryZoom: return "See the difference"
            case .done: return "You're ready!"
            }
        }

        var icon: String {
            switch self {
            case .chooseMouse: return "computermouse.fill"
            case .accessibility: return "hand.raised.fill"
            case .inputMonitoring: return "antenna.radiowaves.left.and.right"
            case .nativeZoom: return "magnifyingglass"
            case .rollWheel: return "arrow.left.and.right"
            case .tryZoom: return "plus.magnifyingglass"
            case .done: return "checkmark.seal.fill"
            }
        }
    }

    private var eligibleMice: [DeviceFingerprint] {
        controller.connectedDevices.filter { !$0.isBuiltInOrTrackpad }
    }

    private var targetDevice: DeviceFingerprint? {
        if let id = selectedRegistryID,
           let mouse = eligibleMice.first(where: { $0.registryEntryID == id }) {
            return mouse
        }
        if let key = controller.preferences.selectedDeviceKey {
            let matched = eligibleMice.filter { $0.localSelectionKey == key }
            if matched.count == 1 { return matched.first }
        }
        return eligibleMice.count == 1 ? eligibleMice.first : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(step == .done ? "Setup complete" : "One-time setup · Step \(step.rawValue + 1) of 6")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ProgressView(value: min(6, Double(step.rawValue + 1)), total: 6)
                    .accessibilityLabel("Setup progress")
                    .accessibilityValue(step == .done ? "Complete" : "Step \(step.rawValue + 1) of 6")
            }
            Image(systemName: step.icon)
                .font(.system(size: 46, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(height: 60)
                .accessibilityHidden(true)

            Text(step.title)
                .font(.system(size: 27, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)

            stepContent
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 12)
            Divider()

            HStack(spacing: 12) {
                if step != .done {
                    Button("Cancel") { close() }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityHint("Leaves normal mouse input intact.")
                    if step.rawValue > 0 {
                        Button("Back") { goBack() }
                    }
                }
                Spacer()
                primaryAction
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 460)
        .frame(minHeight: 470)
        .onAppear { controller.refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            controller.refreshPermissions()
        }
        .onDisappear {
            if !completed { controller.cancelCalibration() }
        }
    }

    @ViewBuilder
    private var stepContent: some View {
        switch step {
        case .chooseMouse:
            Text("Pick the mouse whose side wheel should zoom your Mac.")
                .font(.body)
            if eligibleMice.isEmpty {
                Text("Connect your mouse, then click Refresh.")
                    .foregroundStyle(.secondary)
                Button("Refresh") { controller.refreshPermissions() }
            } else {
                Picker("Mouse", selection: Binding<UInt64?>(
                    get: { targetDevice?.registryEntryID },
                    set: { selectedRegistryID = $0 }
                )) {
                    Text("Select a mouse").tag(Optional<UInt64>.none)
                    ForEach(eligibleMice) { device in
                        Text(device.displayName).tag(Optional(device.registryEntryID))
                    }
                }
                .pickerStyle(.radioGroup)
                .accessibilityLabel("Mouse to calibrate")
            }

        case .accessibility:
            Text("macOS needs your permission to turn the thumbwheel into native screen zoom.")
                .font(.body)
            permissionStatus(controller.permissions.accessibilityGranted, label: "Accessibility")
            Text("Enable WheelSee in Privacy & Security → Accessibility. Come back here when you're done.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Accessibility Settings") { PermissionService.openAccessibilitySettings() }

        case .inputMonitoring:
            Text("For Logitech Options+ and other software-managed wheels, input monitoring helps identify your mouse.")
                .font(.body)
            permissionStatus(controller.permissions.inputMonitoringGranted, label: "Input Monitoring")
            Button("Open Input Monitoring Settings") { PermissionService.openInputMonitoringSettings() }
            Button("Continue without this permission") { advance(to: .nativeZoom) }
                .font(.callout)
                .disabled(controller.permissions.inputMonitoringGranted)
                .accessibilityHint("Suitable for mice whose hardware sender is directly identifiable.")

        case .nativeZoom:
            Text("In Accessibility → Zoom, enable “Use scroll gesture with modifier keys to zoom”.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                PermissionService.openAccessibilityZoomSettings()
            } label: {
                Label("Open Zoom Settings", systemImage: "gearshape")
            }
            Text("WheelSee uses your Mac's existing magnification. If you already use it, simply continue.")
                .foregroundStyle(.secondary)

        case .rollWheel:
            Text("Roll only the side wheel left and right, a few gentle turns. Keep the other mouse and trackpad still.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            let progress = controller.calibrationProgress
            HStack(spacing: 20) {
                Image(systemName: progress.attributionReady ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 46))
                    .foregroundStyle(progress.attributionReady ? Color.green : Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(progress.attributionReady ? "Wheel detected!" : "Listening for your wheel")
                        .font(.title3.weight(.semibold))
                    ProgressView(value: progress.attributionReady ? 2 : min(1, Double(max(progress.directSenderMatches, progress.hidCorrelatedMatches))), total: 2)
                        .accessibilityLabel(progress.attributionReady ? "Wheel verified" : "Waiting for verified wheel movement")
                }
            }
            .padding(10)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            Text(progress.statusMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Try again") { startListening() }
                if !controller.permissions.inputMonitoringGranted {
                    Button("Allow Input Monitoring") { advance(to: .inputMonitoring) }
                }
            }

        case .tryZoom:
            Text("Try one small zoom-in. Did the entire screen get larger?")
                .font(.body)
            if controller.calibrationProgress.nativeZoomTestSent {
                Label("Zoom test sent", systemImage: "checkmark.circle")
                    .font(.headline)
            }
            HStack {
                Button("Try zoom") { controller.runAttendedZoomPulseTest(direction: 20) }
                    .buttonStyle(.bordered)
                    .disabled(!controller.calibrationProgress.attributionReady)
                Button("Restore zoom") { controller.runAttendedZoomPulseTest(direction: -20) }
                    .disabled(!controller.calibrationProgress.nativeZoomTestSent)
            }
            Text(controller.calibrationProgress.statusMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Not working? Try the other zoom route") {
                let alternative: ZoomPostDestination = controller.preferences.postDestination == .session ? .hid : .session
                controller.setPostDestination(alternative)
            }
            .font(.callout)
            .disabled(!controller.calibrationProgress.attributionReady)
            Text("You can also use your normal macOS Zoom shortcut to restore the screen.")
                .font(.caption)
                .foregroundStyle(.secondary)

        case .done:
            Text("Your calibration is saved. WheelSee remembers your mouse and restores the setup after a normal restart or reconnect.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Text("Use the side wheel to zoom. The regular wheel and trackpad continue to scroll.")
                .foregroundStyle(.secondary)
            Toggle("Start WheelSee when I sign in", isOn: Binding(
                get: { controller.preferences.launchAtLogin },
                set: { controller.setLaunchAtLogin($0) }
            ))
            if let error = controller.lastLoginItemError {
                Text(error).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func permissionStatus(_ granted: Bool, label: String) -> some View {
        Label(granted ? "\(label) granted" : "\(label) not granted",
              systemImage: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.headline)
            .foregroundStyle(granted ? Color.green : Color.orange)
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch step {
        case .chooseMouse:
            Button("Next") { advance(to: .accessibility) }
                .disabled(targetDevice == nil)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .accessibility:
            Button(controller.permissions.accessibilityGranted ? "Next" : "Allow") {
                if controller.permissions.accessibilityGranted {
                    advance(to: .inputMonitoring)
                } else {
                    _ = PermissionService.requestAccessibilityPermissionPrompt()
                    PermissionService.openAccessibilitySettings()
                    controller.refreshPermissions()
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        case .inputMonitoring:
            Button(controller.permissions.inputMonitoringGranted ? "Next" : "Allow") {
                if controller.permissions.inputMonitoringGranted {
                    advance(to: .nativeZoom)
                } else {
                    _ = PermissionService.requestInputMonitoringPermissionPrompt()
                    PermissionService.openInputMonitoringSettings()
                    controller.refreshPermissions()
                }
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        case .nativeZoom:
            Button("Next") { advance(to: .rollWheel) }
                .disabled(!controller.permissions.accessibilityGranted || targetDevice == nil)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        case .rollWheel:
            Button("Next") {
                controller.stopListening()
                advance(to: .tryZoom)
            }
            .disabled(!controller.calibrationProgress.attributionReady)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        case .tryZoom:
            Button("Yes, it worked!") {
                if controller.confirmCalibrationAndEnable(enableImmediately: true) {
                    completed = true
                    advance(to: .done)
                } else if !controller.calibrationProgress.attributionReady {
                    advance(to: .rollWheel)
                }
            }
            .disabled(!controller.calibrationProgress.attributionReady || !controller.calibrationProgress.nativeZoomTestSent)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
        case .done:
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
        }
    }

    private func advance(to next: Step) {
        if reduceMotion { step = next }
        else { withAnimation(.easeInOut(duration: 0.16)) { step = next } }
        if next == .rollWheel { startListening() }
    }

    private func startListening() {
        guard let device = targetDevice else { return }
        selectedRegistryID = device.registryEntryID
        controller.beginCalibration(for: device)
    }

    private func goBack() {
        if step == .rollWheel || step == .tryZoom { controller.cancelCalibration() }
        if let previous = Step(rawValue: step.rawValue - 1) {
            advance(to: previous)
        }
    }

    private func close() {
        controller.cancelCalibration()
        dismiss()
    }
}
