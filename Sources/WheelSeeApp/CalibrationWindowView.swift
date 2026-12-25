import AppKit
import Combine
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

/// A compact, attended wizard. Permission pages appear only when required;
/// a persisted checkpoint restores navigation, never permission or live evidence.
@MainActor
struct CalibrationWindowView: View {
    @ObservedObject var controller: WheelSeeController
    let resumeStore: SetupResumeStore
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step: SetupCheckpoint.Stage = .chooseMouse
    @State private var checkpoint = SetupCheckpoint()
    @State private var selectedRegistryID: UInt64?
    @State private var resumeWaitingForDevice = false
    @State private var initialized = false
    @State private var storageError = false
    @AccessibilityFocusState private var titleFocused: Bool

    private var eligibleMice: [DeviceFingerprint] {
        controller.connectedDevices.filter { !$0.isBuiltInOrTrackpad }
    }

    private var targetDevice: DeviceFingerprint? {
        if let id = selectedRegistryID,
           let mouse = eligibleMice.first(where: { $0.registryEntryID == id }) { return mouse }
        if let key = checkpoint.selectedDeviceKey {
            let matches = eligibleMice.filter { $0.localSelectionKey == key }
            return matches.count == 1 ? matches.first : nil
        }
        if let key = controller.preferences.selectedDeviceKey {
            let matches = eligibleMice.filter { $0.localSelectionKey == key }
            if matches.count == 1 { return matches.first }
        }
        return eligibleMice.count == 1 ? eligibleMice.first : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 50, height: 50)
                    .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(step == .done ? "Setup complete" : "One-time setup")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(title).font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            ProgressView(value: Double(step.rawValue + 1), total: 7)
                .accessibilityLabel("Setup progress")
                .accessibilityValue(step == .done ? "Complete" : title)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    stepContent
                    if storageError {
                        Label("Couldn't save setup progress. Try again before opening System Settings.", systemImage: "exclamationmark.circle")
                            .font(.callout).foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 2)
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                if step != .done {
                    Button("Cancel") { cancelAndClose() }.keyboardShortcut(.cancelAction)
                    if step != .chooseMouse { Button("Back") { goBack() } }
                }
                Spacer()
                primaryAction
            }
            .controlSize(.large)
        }
        .padding(18)
        .frame(minWidth: 300, minHeight: 240)
        .onAppear { restoreNavigation() }
        .onDisappear { initialized = false }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if initialized { controller.refreshPermissions(); reconcile() }
        }
        .onReceive(controller.$permissions.removeDuplicates()) { _ in
            Task { @MainActor in if initialized { reconcile() } }
        }
        .onReceive(controller.$connectedDevices.removeDuplicates()) { _ in
            Task { @MainActor in if initialized { reconcile() } }
        }
        .onReceive(controller.$calibrationProgress.removeDuplicates()) { progress in
            guard step == .rollWheel, progress.attributionReady else { return }
            Task { @MainActor in
                guard initialized, step == .rollWheel, controller.calibrationProgress.attributionReady else { return }
                controller.stopListening()
                transition(.tryZoom)
            }
        }
        // Bounded polling only while a missing-permission page is visible. No
        // running wizard means no extra timer or permission polling overhead.
        .task(id: step) {
            guard step == .accessibility || step == .inputMonitoring else { return }
            while !Task.isCancelled {
                let current = PermissionService.currentSnapshot(inputMonitoringRequired: controller.permissions.inputMonitoringRequired)
                if current != controller.permissions { controller.refreshPermissions() }
                reconcile()
                do { try await Task.sleep(nanoseconds: 400_000_000) } catch { break }
            }
        }
    }

    private var title: String {
        switch step {
        case .chooseMouse: return "Choose your mouse"
        case .accessibility: return "Allow Accessibility"
        case .inputMonitoring: return "Allow Input Monitoring"
        case .nativeZoom: return "Set up Mac Zoom"
        case .rollWheel: return "Turn your thumbwheel"
        case .tryZoom: return "Try your new zoom"
        case .done: return "You're ready!"
        }
    }

    private var icon: String {
        switch step {
        case .chooseMouse: return "computermouse.fill"
        case .accessibility: return "hand.raised.fill"
        case .inputMonitoring: return "antenna.radiowaves.left.and.right"
        case .nativeZoom: return "magnifyingglass"
        case .rollWheel: return "arrow.left.and.right"
        case .tryZoom: return "plus.magnifyingglass"
        case .done: return "checkmark.seal.fill"
        }
    }

    @ViewBuilder private var stepContent: some View {
        switch step {
        case .chooseMouse:
            Text("Choose the mouse whose side wheel should zoom your Mac.")
            if eligibleMice.isEmpty {
                Text("Connect your mouse to continue.").foregroundStyle(.secondary)
                Button("Refresh") { controller.refreshPermissions() }
            } else {
                Picker("Mouse", selection: Binding<UInt64?>(
                    get: { targetDevice?.registryEntryID }, set: { selectedRegistryID = $0; resumeWaitingForDevice = false }
                )) {
                    Text("Select a mouse").tag(Optional<UInt64>.none)
                    ForEach(eligibleMice) { Text($0.displayName).tag(Optional($0.registryEntryID)) }
                }
                .pickerStyle(.menu)
                .accessibilityLabel("Mouse to calibrate")
            }
        case .accessibility:
            Text("WheelSee needs permission to control your Mac's native screen zoom.")
            Text("Turn on WheelSee in Accessibility settings. Setup continues automatically when access is granted.")
                .foregroundStyle(.secondary)
        case .inputMonitoring:
            Text("Input Monitoring helps WheelSee recognize the thumbwheel when Logitech Options+ is running.")
            Text("If macOS asks you to quit and reopen, WheelSee will resume this setup automatically.")
                .foregroundStyle(.secondary)
            Button("Continue without this permission") {
                checkpoint.inputMonitoringSkipped = true
                if persist() { advanceAfterPermissions() }
            }
            .font(.callout)
            .accessibilityHint("Only directly identifiable mouse input can work without this permission.")
        case .nativeZoom:
            Text("Enable ‘Use scroll gesture with modifier keys to zoom’ in macOS Accessibility → Zoom, if you haven't already.")
            Button { PermissionService.openAccessibilityZoomSettings() } label: {
                Label("Open Zoom Settings", systemImage: "gearshape")
            }
            Text("Already use Mac Zoom? Continue to test your wheel.").foregroundStyle(.secondary)
        case .rollWheel:
            Text("Roll only the side wheel left and right a few times. Keep other mice and the trackpad still.")
            let progress = controller.calibrationProgress
            HStack(spacing: 12) {
                Image(systemName: progress.attributionReady ? "checkmark.circle.fill" : "circle.dashed")
                    .font(.system(size: 32)).foregroundStyle(progress.attributionReady ? Color.green : Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(progress.attributionReady ? "Wheel detected" : "Listening for your wheel").font(.headline)
                    ProgressView(value: progress.attributionReady ? 2 : min(1, Double(max(progress.directSenderMatches, progress.hidCorrelatedMatches))), total: 2)
                        .accessibilityLabel(progress.attributionReady ? "Wheel verified" : "Waiting for verified wheel movement")
                }
            }
            .padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Text(progress.statusMessage).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Try again") { startListening() }
                if !controller.permissions.inputMonitoringGranted {
                    Button("Allow Input Monitoring") {
                        controller.cancelCalibration(); checkpoint.inputMonitoringSkipped = false
                        if persist() { transition(.inputMonitoring) }
                    }
                }
            }
        case .tryZoom:
            Text("Try one small zoom-in. Did the entire screen get larger?")
            HStack {
                Button("Try zoom") { controller.runAttendedZoomPulseTest(direction: 20) }
                    .disabled(!controller.calibrationProgress.attributionReady)
                Button("Restore zoom") { controller.runAttendedZoomPulseTest(direction: -20) }
                    .disabled(!controller.calibrationProgress.nativeZoomTestSent)
            }
            Text(controller.calibrationProgress.statusMessage).font(.callout).foregroundStyle(.secondary)
            Button("Not working? Try the other zoom route") {
                let other: ZoomPostDestination = controller.preferences.postDestination == .session ? .hid : .session
                controller.setPostDestination(other)
            }
            .font(.callout).disabled(!controller.calibrationProgress.attributionReady)
            Button("Open Zoom Settings") { PermissionService.openAccessibilityZoomSettings() }.font(.callout)
        case .done:
            Text("Your calibration is saved. WheelSee remembers your mouse after a normal restart or reconnect.")
            Text("Use the side wheel to zoom. Other input passes through unchanged.").foregroundStyle(.secondary)
            Toggle("Start WheelSee when I sign in", isOn: Binding(
                get: { controller.preferences.launchAtLogin }, set: { controller.setLaunchAtLogin($0) }
            ))
            if let error = controller.lastLoginItemError { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }

    @ViewBuilder private var primaryAction: some View {
        switch step {
        case .chooseMouse:
            Button("Continue") { chooseMouse() }.disabled(targetDevice == nil)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .accessibility:
            Button("Open Accessibility Settings") {
                guard persist() else { return }
                _ = PermissionService.requestAccessibilityPermissionPrompt()
                PermissionService.openAccessibilitySettings()
                controller.refreshPermissions(); reconcile()
            }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .inputMonitoring:
            Button("Open Input Monitoring Settings") {
                guard persist() else { return }
                _ = PermissionService.requestInputMonitoringPermissionPrompt()
                PermissionService.openInputMonitoringSettings()
                controller.refreshPermissions(); reconcile()
            }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .nativeZoom:
            Button("Continue") {
                checkpoint.nativeZoomAcknowledged = true
                if persist() { advanceAfterPermissions() }
            }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .rollWheel:
            Button("Continue") { controller.stopListening(); transition(.tryZoom) }
                .disabled(!controller.calibrationProgress.attributionReady)
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .tryZoom:
            Button("Yes, it worked!") {
                if controller.confirmCalibrationAndEnable(enableImmediately: true) {
                    resumeStore.clear(); transition(.done)
                } else if !controller.calibrationProgress.attributionReady { transition(.rollWheel) }
            }
            .disabled(!controller.calibrationProgress.attributionReady || !controller.calibrationProgress.nativeZoomTestSent)
            .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        case .done:
            Button("Done") { resumeStore.clear(); onClose() }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        }
    }

    private func restoreNavigation() {
        guard !initialized else { return }
        controller.refreshPermissions()
        if let saved = resumeStore.load() {
            checkpoint = saved
            resumeWaitingForDevice = saved.selectedDeviceKey != nil
        }
        initialized = true
        if resumeWaitingForDevice, targetDevice != nil { resumeWaitingForDevice = false; advanceAfterPermissions() }
    }

    private func chooseMouse() {
        guard let device = targetDevice else { return }
        selectedRegistryID = device.registryEntryID
        resumeWaitingForDevice = false
        let alreadyVerified = controller.preferences.autoRebindCalibration.map {
            $0.localSelectionKey == device.localSelectionKey && $0.nativeZoomVerified && $0.osVersionString == NativeZoomAdapter.currentOSVersionString
        } ?? false
        checkpoint = SetupCheckpoint(selectedDeviceKey: device.localSelectionKey, nativeZoomAcknowledged: alreadyVerified)
        controller.refreshPermissions()
        if persist() { advanceAfterPermissions() }
    }

    @discardableResult private func persist() -> Bool {
        storageError = !resumeStore.save(checkpoint)
        return !storageError
    }

    private func advanceAfterPermissions() {
        transition(checkpoint.nextStage(deviceIsAvailable: targetDevice != nil, permissions: controller.permissions))
    }

    private func reconcile() {
        guard initialized, step != .done else { return }
        if step == .chooseMouse {
            if resumeWaitingForDevice, targetDevice != nil { resumeWaitingForDevice = false; advanceAfterPermissions() }
            return
        }
        if targetDevice == nil {
            controller.cancelCalibration(); resumeWaitingForDevice = true; transition(.chooseMouse); return
        }
        if !controller.permissions.accessibilityGranted && step != .accessibility {
            controller.cancelCalibration(); transition(.accessibility); return
        }
        if step == .accessibility && controller.permissions.accessibilityGranted { advanceAfterPermissions() }
        else if step == .inputMonitoring && controller.permissions.inputMonitoringGranted { advanceAfterPermissions() }
    }

    private func transition(_ next: SetupCheckpoint.Stage) {
        guard next != step else { return }
        if reduceMotion { step = next }
        else { withAnimation(.easeInOut(duration: 0.14)) { step = next } }
        if next == .rollWheel { startListening() }
        Task { @MainActor in titleFocused = true }
    }

    private func startListening() {
        guard let device = targetDevice else { return }
        selectedRegistryID = device.registryEntryID
        controller.beginCalibration(for: device)
    }

    private func goBack() {
        if step == .rollWheel || step == .tryZoom { controller.cancelCalibration() }
        switch step {
        case .tryZoom: transition(.rollWheel)
        case .rollWheel:
            checkpoint.nativeZoomAcknowledged = false; _ = persist(); transition(.nativeZoom)
        default:
            resumeWaitingForDevice = false; transition(.chooseMouse)
        }
    }

    private func cancelAndClose() {
        controller.cancelCalibration(); resumeStore.clear(); onClose()
    }
}
