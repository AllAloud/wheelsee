import AppKit
import SwiftUI
import WheelSeeCore
import WheelSeeMacOS

struct MenuBarContentView: View {
    @ObservedObject var controller: WheelSeeController
    @ObservedObject var updater: WheelSeeUpdater
    let openCalibration: () -> Void
    @State private var showSetupGuide = false
    @State private var showDriverDetails = false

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

            if updater.available {
                Toggle("Check for updates automatically", isOn: Binding(
                    get: { updater.automaticChecks }, set: { updater.setAutomaticChecks($0) }))
                Toggle("Download and install updates automatically", isOn: Binding(
                    get: { updater.automaticInstall }, set: { updater.setAutomaticInstall($0) }))
                    .disabled(!updater.automaticChecks)
                Button("Check for Updates…") { updater.checkNow() }
                    .disabled(!updater.canCheck)
                Divider()
            } else if updater.configurationUnavailable {
                Text("Updates unavailable in this build.").font(.caption).foregroundStyle(.secondary)
                Divider()
            }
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
                Text("WheelSee — \(controller.statusTitleForUI)")
                    .font(.headline)
                Spacer()
                Text("v\(WheelSeeConstants.marketingVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(controller.statusDescriptionForUI)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("WheelSee status: \(controller.statusTitleForUI). \(controller.statusDescriptionForUI)")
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
            .disabled(controller.verticalSetupCapturing || controller.executableReplaced
                || (controller.activeCalibration == nil && controller.preferences.autoRebindCalibration == nil)
                || !controller.permissions.accessibilityGranted)
            .accessibilityHint(
                controller.activeCalibration == nil
                    ? "Calibrate a selected mouse before enabling thumbwheel zoom."
                    : "Turns native thumbwheel zoom on or off."
            )

            if !controller.verticalSetupRequested &&
                (controller.verticalCompatibilityAvailable || controller.preferences.verticalCompatibilityEnabled) {
                Toggle("Logitech scroll compatibility (experimental)", isOn: Binding(
                    get: { controller.preferences.verticalCompatibilityEnabled },
                    set: { controller.setVerticalCompatibilityEnabled($0) }
                ))
                .disabled(controller.executableReplaced)
                .accessibilityHint("Optional full-screen Zoom compatibility trial. One display only; requires a verified Options+ mouse. Uses undocumented read-only geometry; preserves momentum. Off by default.")
                if controller.preferences.verticalCompatibilityEnabled {
                    Text(controller.verticalCompatibilityActive
                        ? "Mouse and driver ready. Geometry must also be verified."
                        : "Requires a uniquely verified Options+ mouse and both permissions. Normal scroll is unchanged.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(controller.verticalCompatibilityGeometryStatus)
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if controller.verticalCompatibilityActive {
                        Button("Confirm Full Screen Zoom — test for 5 min") {
                            controller.startAttendedVerticalTrial(useWindowLocation: false)
                        }
                        .accessibilityHint("Only start if macOS is currently magnified using Full Screen Zoom, not Split Screen or Picture in Picture.")
                        Button("Test deeper same-window route — 5 min") {
                            controller.startAttendedVerticalTrial(useWindowLocation: true)
                        }
                        .accessibilityHint("Experimental. Only start if currently magnified using Full Screen Zoom. Leaves unproven recipients unchanged.")
                        Button("End attended trial") { controller.stopAttendedVerticalTrial() }
                    }
                }
            }
            if !controller.executableReplaced && (controller.verticalSetupRequested
                || (controller.verticalSetupCandidate != nil && !controller.verticalCompatibilityAvailable)) {
                VStack(alignment: .leading, spacing: 6) {
                    if controller.verticalSetupRequested {
                        Text(controller.verticalSetupMessage).font(.caption).fixedSize(horizontal: false, vertical: true)
                        if controller.verticalSetupCapturing {
                            Text("Observed: \(controller.verticalSetupPositive)/2 one direction, \(controller.verticalSetupNegative)/2 other direction")
                                .font(.caption).accessibilityLabel("Vertical observation progress")
                                .accessibilityValue("\(controller.verticalSetupPositive) of 2, \(controller.verticalSetupNegative) of 2")
                            Button("Enable compatibility") { controller.finishVerticalCompatibilitySetup() }
                                .buttonStyle(.borderedProminent).disabled(!controller.verticalSetupReady)
                        } else {
                            Button("Start input check") { controller.beginVerticalCompatibilitySetup() }
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Cancel setup") { controller.cancelVerticalCompatibilitySetup() }
                    } else if let device = controller.verticalSetupCandidate {
                        Button("Set up Logitech scroll compatibility…") { controller.beginVerticalCompatibilitySetup() }
                            .buttonStyle(.bordered)
                            .accessibilityHint("Observe the main wheel of \(device.displayName) without remapping input or calibrating thumbwheel zoom.")
                    }
                }
            }
            if controller.preferences.isEnabled || controller.preferences.verticalCompatibilityEnabled {
                Button(role: .destructive) {
                    controller.disableImmediately()
                } label: {
                    Label("Disable Immediately (Pass Through)", systemImage: "hand.raised.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityHint("Immediately stops all scroll interception and restores normal horizontal scrolling.")
            }

            if controller.permissions.missingAccessibility
                || controller.permissions.missingRequiredInputMonitoring
                || controller.permissions.requiredMonitoringUnavailable || controller.needsVerticalAccess {
                PermissionRecoveryControls(controller: controller)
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
                .disabled(controller.verticalSetupRequested)
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "computermouse").font(.title3).frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(controller.driverPresence.displayName).font(.caption).fontWeight(.semibold)
                    Text(controller.mouseProfileStatus.routeDescription)
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .accessibilityElement(children: .combine)
            DisclosureGroup("Mouse & driver details", isExpanded: $showDriverDetails) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Mouse: \(selectedDevice?.displayName ?? controller.preferences.selectedDeviceDisplayName ?? "Not selected")")
                    Text("Driver: \(controller.driverPresence.displayName)")
                    Text("Profile: \(controller.mouseProfileStatus.routeDescription)")
                    Text("Thumbwheel zoom: \(controller.mouseProfileStatus.horizontalDescription)")
                    Text("Logitech scroll compatibility: \(controller.mouseProfileStatus.verticalDescription)")
                    Text("Profiles switch automatically only between verified modes. Other driver detection does not establish compatibility.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button("Recheck mouse and driver") { controller.refreshPermissions(userInitiated: true) }
                        .accessibilityHint("Refreshes current permissions, mouse detection and verified profile selection without changing system settings.")
                }
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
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
                    .disabled(controller.verticalSetupRequested)
                    .accessibilityHint("Clears the current mouse calibration and returns WheelSee to pass-through mode.")
                }
            } else if let saved = controller.preferences.autoRebindCalibration {
                Text("Calibration saved for \(saved.displayName). Waiting for safe reconnection.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("One-time setup needed. Normal scrolling passes through.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Button {
                openCalibration()
            } label: {
                Label(controller.preferences.autoRebindCalibration == nil ? "Set Up WheelSee…" : "Recalibrate…", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(controller.verticalSetupRequested || controller.executableReplaced)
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
                Text("2. In Logi Options+, keep the thumbwheel mapped to Horizontal Scroll and grant Input Monitoring so WheelSee can passively observe HID++ 0x2150 thumbwheel notifications alongside Options+.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Button("Open Zoom Settings") {
                        PermissionService.openAccessibilityZoomSettings()
                    }
                    Button("Input Monitoring") {
                        PermissionService.openInputMonitoringSettings()
                    }
                }
                .font(.caption2)

                if let reason = controller.lastHorizontalPassThroughReason {
                    Text("Last wheel pass-through: \(reason.rawValue)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button(controller.routingDiagnosticsActive ? "Stop test and show counts" : "Start 45-second scroll isolation test") {
                    if controller.routingDiagnosticsActive {
                        controller.endRoutingDiagnostics()
                    } else {
                        controller.beginRoutingDiagnostics()
                    }
                }
                .disabled(!controller.operationalState.isActive && !controller.routingDiagnosticsActive)
                .font(.caption2)
                .accessibilityHint("Collects local aggregate scroll routing counts at two event stages for up to 45 seconds. No personal input or device identifiers are saved.")
                if let report = controller.routingDiagnosticsReport {
                    let late = report.annotatedScroll
                    Text("Annotated-session observation: \(late.status.rawValue). Counts are not matched event identities.")
                        .font(.caption2).fixedSize(horizontal: false, vertical: true)
                    Text("Verified driver source: \(late.driver.horizontal) horizontal, \(late.driver.mixed) mixed (\(late.driver.horizontalMomentum) horizontal-bearing momentum); vertical \(late.driver.verticalFresh) fresh, \(late.driver.verticalContinuation) continuation, \(late.driver.verticalMomentum) momentum. Other sources: \(late.other.horizontal) horizontal, \(late.other.mixed) mixed, \(late.other.verticalFresh) fresh vertical, \(late.other.verticalContinuation) continuation, \(late.other.verticalMomentum) momentum.")
                        .font(.caption2).fixedSize(horizontal: false, vertical: true)
                    Text("Backing scroll witness: \(report.backingScroll.attempted) selected copies, \(report.backingScroll.readable) readable, \(report.backingScroll.retainedHorizontal) nonzero horizontal, \(report.backingScroll.sharedObject) shared object, \(report.backingScroll.distinctObject) distinct object, \(report.backingScroll.originalChanged) original changed, \(report.backingScroll.absent) absent, \(report.backingScroll.unavailable) unavailable, \(report.backingScroll.otherTypeOrInvalid) other/invalid.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                    Text("Observed input: \(report.selectedHIDHorizontal) selected HID horizontal, \(report.selectedHIDVertical) vertical, \(report.selectedHIDPPReports) selected HID++ reports (\(report.selectedHIDPPRotations) rotations).")
                        .font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Deeper route: \(report.verticalWindowCandidates) candidates, \(report.verticalWindowRejected) same-window/copy holds.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Test: \(report.seen) seen, \(report.zoomPosted) zoom posts, \(report.consumed) consumed, \(report.neutralized) zeroed copies, \(report.verticalLocationCorrected) vertical location corrections (\(report.verticalCompatibilityAttributed) attributed, \(report.verticalGeometryUnavailable) no valid geometry/target), \(report.original) original (\(report.horizontalOriginal) horizontal, \(report.verticalOrMixedOriginal) vertical/mixed, \(report.momentumOriginal) momentum), \(report.copyFailed) copy failures, \(report.emitFailed) emit failures, \(report.cancelledBeforeRoute) cancelled.")
                        .font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Vertical pointer deviation (near ≤16 points / 17–64 / >64 / stale): verified driver \(report.driverVerticalLocation.near)/\(report.driverVerticalLocation.intermediate)/\(report.driverVerticalLocation.far)/\(report.driverVerticalLocation.staleOrInvalid); other sources \(report.otherVerticalLocation.near)/\(report.otherVerticalLocation.intermediate)/\(report.otherVerticalLocation.far)/\(report.otherVerticalLocation.staleOrInvalid).")
                        .font(.caption2).fixedSize(horizontal: false, vertical: true)
                    Text("Tap interruptions: \(report.tapDisabledByTimeout) timeout, \(report.tapDisabledByUserInput) user input; \(report.tapReenableIssued) re-enable requests, \(report.tapRecoveryStopped) stopped.")
                        .font(.caption2).fixedSize(horizontal: false, vertical: true)
                    ForEach(PassThroughReason.allCases.filter { report.reasons[$0, default: 0] > 0 }, id: \.self) { reason in
                        Text("\(reason.rawValue): \(report.reasons[reason, default: 0]) total, \(report.horizontalOriginalReasons[reason, default: 0]) horizontal")
                            .font(.caption2)
                    }
                }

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
                controller.refreshPermissions(userInitiated: true)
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
        if controller.needsPermissionRecovery { return .orange }
        switch controller.operationalState {
        case .active:
            return .green
        case .disabled, .awaitingCalibration:
            return .secondary
        case .permissionRequired, .deviceUnavailable, .monitoringUnavailable:
            return .orange
        case .routeUnqualified, .error:
            return .red
        }
    }
}
