import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

struct CalibrationWindowView: View {
    @ObservedObject var controller: WheelSeeController
    @Environment(\.dismiss) private var dismiss

    private var eligibleMice: [DeviceFingerprint] {
        controller.connectedDevices.filter { !$0.isBuiltInOrTrackpad }
    }

    private var targetDevice: DeviceFingerprint? {
        if let t = controller.calibrationProgress.targetDevice,
           eligibleMice.contains(where: { $0.registryEntryID == t.registryEntryID }) {
            return t
        }
        if let key = controller.preferences.selectedDeviceKey,
           let matched = eligibleMice.first(where: { $0.localSelectionKey == key }) {
            return matched
        }
        return eligibleMice.first
    }

    private var attributionReady: Bool {
        controller.calibrationProgress.directSenderMatches >= 2
            || (controller.calibrationProgress.hidCorrelatedMatches >= 2
                && controller.calibrationProgress.ambiguousEvents == 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Attended Thumbwheel Calibration")
                .font(.title3)
                .fontWeight(.semibold)

            Text("WheelSee stays pass-through until your physical mouse is positively identified and you visually confirm native macOS screen magnification.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            GroupBox("Step 1 — Prerequisites & Mouse") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Accessibility Permission:")
                        Spacer()
                        Text(controller.permissions.accessibilityGranted ? "Granted" : "Required")
                            .foregroundStyle(controller.permissions.accessibilityGranted ? .green : .orange)
                    }
                    .accessibilityElement(children: .combine)

                    if !controller.permissions.accessibilityGranted {
                        HStack {
                            Button("Request Permission") {
                                _ = PermissionService.requestAccessibilityPermissionPrompt()
                                controller.refreshPermissions()
                            }
                            .accessibilityHint("Prompts macOS to register WheelSee in Accessibility settings.")

                            Button("Open Accessibility Settings") {
                                PermissionService.openAccessibilitySettings()
                            }
                            .accessibilityHint("Opens System Settings to Privacy and Security Accessibility.")
                        }
                    }

                    HStack {
                        Text("Input Monitoring (only if driver strips sender ID):")
                            .font(.caption)
                        Spacer()
                        Text(controller.permissions.inputMonitoringGranted ? "Granted" : "Optional")
                            .font(.caption)
                            .foregroundStyle(controller.permissions.inputMonitoringGranted ? .green : .secondary)
                    }
                    .accessibilityElement(children: .combine)

                    if !controller.permissions.inputMonitoringGranted {
                        Button("Open Input Monitoring Settings") {
                            PermissionService.openInputMonitoringSettings()
                        }
                        .font(.caption)
                        .accessibilityHint("Opens System Settings to Privacy and Security Input Monitoring.")
                    }

                    Toggle(
                        "Allow Experimental Logi Options+ Correlation",
                        isOn: Binding(
                            get: { controller.preferences.allowExperimentalVendorCorrelation },
                            set: { controller.setAllowExperimentalVendorCorrelation($0) }
                        )
                    )
                    .font(.caption)
                    .accessibilityHint("Off by default. Enables experimental vendor-report correlation when Logi Options+ strips hardware sender IDs.")

                    HStack {
                        Text("macOS Native Zoom:")
                        Spacer()
                        Button("Open Zoom Settings") {
                            PermissionService.openAccessibilityZoomSettings()
                        }
                        .accessibilityHint("Opens System Settings Accessibility Zoom without modifying your preferences.")
                    }

                    if let dev = targetDevice {
                        Text("Target device: \(dev.displayName)")
                            .font(.subheadline)
                            .fontWeight(.medium)
                    } else {
                        Text("No external mouse connected.")
                            .foregroundStyle(.orange)
                    }
                }
                .padding(6)
            }

            GroupBox("Step 2 — Verify Selected Thumbwheel Attribution") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(controller.calibrationProgress.statusMessage)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 16) {
                        Text("Direct matches: \(controller.calibrationProgress.directSenderMatches)")
                        Text("HID matches: \(controller.calibrationProgress.hidCorrelatedMatches)")
                        Text("Ambiguous: \(controller.calibrationProgress.ambiguousEvents)")
                    }
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityElement(children: .combine)

                    HStack {
                        Button(controller.calibrationProgress.isCapturing ? "Restart Listen" : "Start Listen-Only Capture") {
                            if let dev = targetDevice {
                                controller.beginCalibration(for: dev)
                            }
                        }
                        .disabled(targetDevice == nil || !controller.permissions.accessibilityGranted)
                        .accessibilityHint("Listens to scroll events without intercepting them to verify your selected mouse.")

                        if controller.calibrationProgress.isCapturing {
                            Button("Stop Listening") {
                                controller.stopListening()
                            }
                            .accessibilityHint("Stops listen-only capture without discarding matched attribution.")
                        }
                    }
                }
                .padding(6)
            }

            GroupBox("Step 3 — Visually Confirm Native Screen Zoom") {
                VStack(alignment: .leading, spacing: 8) {
                    Picker(
                        "Event destination",
                        selection: Binding<ZoomPostDestination>(
                            get: { controller.preferences.postDestination },
                            set: { controller.setPostDestination($0) }
                        )
                    ) {
                        ForEach(ZoomPostDestination.allCases, id: \.self) { dest in
                            Text(dest.displayName).tag(dest)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel("Native zoom event post destination")

                    Text("Send one modest native zoom pulse (+20 px). Use the Restore button or Option+Command+8 / Control+scroll to return to 100%.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button("Send Zoom In Pulse (+20 px)") {
                            controller.runAttendedZoomPulseTest(direction: 20)
                        }
                        .disabled(!attributionReady)
                        .accessibilityHint("Sends a single modest native zoom-in event so you can visually verify magnification.")

                        Button("Send Restore Pulse (-20 px)") {
                            controller.runAttendedZoomPulseTest(direction: -20)
                        }
                        .disabled(!controller.calibrationProgress.nativeZoomTestSent)
                        .accessibilityHint("Sends a matching zoom-out pulse to restore screen scale.")
                    }
                }
                .padding(6)
            }

            Spacer()

            HStack {
                Button("Cancel & Pass Through") {
                    controller.cancelCalibration()
                    dismiss()
                }
                .accessibilityHint("Cancels calibration and leaves all mouse scrolling untouched.")

                Spacer()

                Button("Confirm Magnification Worked & Enable") {
                    if controller.confirmCalibrationAndEnable(enableImmediately: true) {
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!attributionReady || !controller.calibrationProgress.nativeZoomTestSent)
                .accessibilityHint("Confirms you visually saw native screen zoom and enables WheelSee for the selected mouse.")
            }
        }
        .padding(18)
    }
}
