import CoreFoundation
import CoreGraphics
import CWheelSeeSPI
import Foundation
import WheelSeeCore
import WheelSeeMacOS

private func printUsage() {
    print("""
    wheelsee-probe — Gate A attended diagnostic & native zoom feasibility CLI

    Subcommands:
      check-env
          Read-only environment check: permissions, SPI self-check, dynamic sender
          bridge availability, and connected nonexclusive HID pointing devices
          (never reads or prints hardware serial numbers).

      listen [--seconds N]
          Listen-only scroll & nonexclusive HID attribution diagnostic (default 15s,
          max 120s). Never intercepts or modifies events. Never captures keyboard
          input or writes persistent raw logs. Press Ctrl-C at any time to stop.

      zoom-test --confirm-attended [--delta N] [--tap session|hid] [--reverse]
          Controlled, single-shot bounded native macOS Accessibility Zoom probe.
          Sends ONE small native Zoom event (type 28 via field 55, no modifier
          injection), optionally followed by its exact opposite after 1.5s when
          `--reverse` is passed. Restore zoom with Option+Command+8 or Control+scroll
          at any time.
    """)
}

private func parseIntArg(_ flag: String, args: [String], default defaultValue: Int) -> Int {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count,
          let val = Int(args[idx + 1]) else {
        return defaultValue
    }
    return val
}

private func parseStringArg(_ flag: String, args: [String], default defaultValue: String) -> String {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else {
        return defaultValue
    }
    return args[idx + 1]
}

private func runCheckEnv() {
    let perms = PermissionService.currentSnapshot(inputMonitoringRequired: true)
    let zoomSelfCheck = NativeZoomAdapter.performInMemorySelfCheck()
    let senderBridge = ws_spi_sender_id_available()

    print("=== WheelSee Gate A Environment Check ===")
    print("Bundle target:          \(WheelSeeConstants.bundleIdentifier) (v\(WheelSeeConstants.marketingVersion))")
    print("Accessibility granted:  \(perms.accessibilityGranted)")
    print("Input Monitoring:       \(perms.inputMonitoringGranted)")
    print("SPI field55->28 check:  \(zoomSelfCheck) (in-memory only; NOT proof of visual zoom)")
    print("Sender ID dlsym bridge: \(senderBridge)")
    let verifiedOptionsPIDs = WheelSeeController.resolveVerifiedOptionsPlusAgentPIDs().sorted()
    print("Options+ verified PIDs: \(verifiedOptionsPIDs)")

    let hid = HIDDeviceMonitor(onDevicesChanged: { _ in }, onRawSample: { _ in })
    let started = hid.start()
    Thread.sleep(forTimeInterval: 0.25)
    let devices = hid.currentDevices()
    hid.stop()

    print("Nonexclusive HID open:  \(started)")
    print("Pointing devices found: \(devices.count)")
    for dev in devices {
        let sendersText = dev.senderRegistryIDs
            .sorted()
            .map { String(format: "0x%llX", $0) }
            .joined(separator: ",")
        print(String(
            format: "  - regID=0x%llX senders=[%@] vid=0x%04X pid=0x%04X transport=%@ hwheel=%@ trackpad=%@ name=%@",
            dev.registryEntryID,
            sendersText,
            dev.vendorID,
            dev.productID,
            dev.transport.displayLabel,
            dev.supportsHorizontalWheel ? "yes" : "no",
            dev.isBuiltInOrTrackpad ? "yes" : "no",
            dev.displayName
        ))
    }
}

private func runListen(seconds: Int) {
    let duration = min(max(seconds, 1), 120)
    print("=== WheelSee Gate A Listen-Only Scroll Diagnostic ===")
    print("Duration: \(duration)s | Mode: listen-only (zero interception, zero keyboard capture, zero log files)")
    print("Press Ctrl-C at any time to stop immediately.")
    print("")

    let deviceNames = LockedBox<[UInt64: String]>([:])

    let hid = HIDDeviceMonitor(
        onDevicesChanged: { devices in
            deviceNames.withLock { names in
                names.removeAll()
                for d in devices {
                    names[d.registryEntryID] = d.displayName
                    for senderID in d.senderRegistryIDs {
                        names[senderID] = d.displayName
                    }
                }
            }
        },
        onRawSample: { sample in
            let name = deviceNames.withLock { $0[sample.registryEntryID] ?? "unknown" }
            print(String(
                format: "[HID  t=%llu] regID=0x%llX (%@) axis=%@ rawDelta=%lld",
                sample.timestampNs / 1_000_000,
                sample.registryEntryID,
                name,
                sample.axis.rawValue,
                sample.rawDelta
            ))
            fflush(stdout)
        },
        onHIDPPSample: { sample in
            let name = deviceNames.withLock { $0[sample.registryEntryID] ?? "unknown" }
            print(String(
                format: "[HID++ 0x2150 t=%llu] regID=0x%llX (%@) slot=%u feat=0x%02X delta=%d state=%u",
                sample.timestampNs / 1_000_000,
                sample.registryEntryID,
                name,
                sample.deviceIndex,
                sample.featureIndex,
                sample.delta,
                sample.state.rawValue
            ))
            fflush(stdout)
        }
    )
    let hidOK = hid.start()
    print("Nonexclusive HID monitor started: \(hidOK)")

    let tap = ScrollEventTap(
        mode: .listenOnly,
        classifyHandler: { _ in .passThrough(.inactiveState) },
        diagnosticObserver: { snap in
            let devName = deviceNames.withLock { names in
                snap.senderID != 0 ? (names[snap.senderID] ?? "unmapped") : "none(stripped)"
            }
            print(String(
                format: "[TAP  t=%llu] f55=%lld sender=0x%llX(%@) pid=%d cont=%@ phase=(%lld,%lld) mod=0x%llX line=(%lld,%lld) pt=(%lld,%lld) fix=(%.3f,%.3f)",
                snap.timestampNs / 1_000_000,
                snap.eventTypeField55,
                snap.senderID,
                devName,
                snap.sourceProcessID,
                snap.isContinuous ? "1" : "0",
                snap.scrollPhase,
                snap.momentumPhase,
                snap.modifiers.rawValue,
                snap.lineAxis1,
                snap.lineAxis2,
                snap.pointAxis1,
                snap.pointAxis2,
                snap.fixedPtAxis1,
                snap.fixedPtAxis2
            ))
            fflush(stdout)
        },
        tapDisabledHandler: { _ in true },
        emitFailureHandler: { _ in }
    )

    guard tap.start() else {
        hid.stop()
        fputs("ERROR: Failed to create listen-only CGEventTap. Grant Accessibility / Input Monitoring first.\n", stderr)
        exit(2)
    }

    Thread.sleep(forTimeInterval: TimeInterval(duration))
    tap.stop()
    hid.stop()
    let lat = tap.latencySummary()
    print("")
    print(String(
        format: "Diagnostic complete. tapSamples=%llu p50=%.4fms p95=%.4fms p99=%.4fms",
        lat.totalRecorded, lat.p50Ms, lat.p95Ms, lat.p99Ms
    ))
}

private func runZoomTest(args: [String]) {
    guard args.contains("--confirm-attended") else {
        fputs("REFUSED: zoom-test requires explicit --confirm-attended flag during an attended Mac session.\n", stderr)
        fputs("Ensure macOS Accessibility Zoom ('Use scroll gesture with modifier keys to zoom') is enabled first.\n", stderr)
        exit(2)
    }

    let rawDelta = parseIntArg("--delta", args: args, default: 4)
    let boundedDelta = Int32(min(max(rawDelta, -20), 20))
    guard boundedDelta != 0 else {
        fputs("ERROR: --delta must be non-zero (bounded to -20..20).\n", stderr)
        exit(2)
    }

    let tapStr = parseStringArg("--tap", args: args, default: "session")
    guard let location = NativeZoomPostLocation(rawValue: tapStr) else {
        fputs("ERROR: --tap must be 'session' or 'hid'.\n", stderr)
        exit(2)
    }
    let reverse = args.contains("--reverse")

    print("=== WheelSee Gate A Attended Native Zoom Test ===")
    print("Post location: \(location.rawValue) | Delta: \(boundedDelta) px | Auto-reverse: \(reverse)")
    print("Note: Constructing/posting an event does NOT prove success. Visually verify real macOS full-screen magnification.")
    print("Restore zoom manually at any time with Option+Command+8 or Control+scroll.")

    let adapter = NativeZoomAdapter(postLocation: location)
    let forward = NormalizedZoomDelta(
        isContinuous: true,
        primaryDelta: boundedDelta,
        fixedPtDelta: Double(boundedDelta)
    )
    let first = adapter.emit(delta: forward)
    print("Pulse 1 posted: succeeded=\(first.succeeded) status=\(first.constructStatus) reason=\(first.reason ?? "none")")

    if reverse && first.succeeded {
        Thread.sleep(forTimeInterval: 1.5)
        let back = NormalizedZoomDelta(
            isContinuous: true,
            primaryDelta: -boundedDelta,
            fixedPtDelta: Double(-boundedDelta)
        )
        let second = adapter.emit(delta: back)
        print("Pulse 2 (reverse) posted: succeeded=\(second.succeeded) status=\(second.constructStatus) reason=\(second.reason ?? "none")")
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else {
    printUsage()
    exit(0)
}

switch cmd {
case "check-env":
    runCheckEnv()
case "listen":
    let secs = parseIntArg("--seconds", args: args, default: 15)
    runListen(seconds: secs)
case "zoom-test":
    runZoomTest(args: args)
default:
    printUsage()
    exit(1)
}
