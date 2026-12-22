import Foundation
import WheelSeeCore

func parseIterations(args: [String]) -> Int {
    guard let idx = args.firstIndex(of: "--iterations"), idx + 1 < args.count,
          let val = Int(args[idx + 1]), val >= 1_000 else {
        return 20_000
    }
    return val
}

let iterations = parseIterations(args: CommandLine.arguments)
let mx4 = DeviceFingerprint(
    registryEntryID: 0x1000_0042,
    vendorID: 0x046D,
    productID: 0xB034,
    locationID: 0x0001_0001,
    productName: "MX Master 4",
    manufacturer: "Logitech",
    transportRaw: "Bluetooth Low Energy",
    supportsHorizontalWheel: true
)

var engine = ZoomClassifierEngine(
    preferences: WheelSeePreferences(isEnabled: true, direction: .normal, sensitivity: 1.0),
    permissions: PermissionSnapshot(accessibilityGranted: true, inputMonitoringGranted: true)
)
engine.registerDevice(mx4)
engine.applyCalibration(
    SelectedDeviceCalibration(
        registryEntryID: mx4.registryEntryID,
        localSelectionKey: mx4.localSelectionKey,
        vendorID: mx4.vendorID,
        productID: mx4.productID,
        locationID: mx4.locationID,
        displayName: mx4.displayName,
        transport: mx4.transport,
        attributionMode: .directSenderID,
        nativeZoomVerified: true,
        calibratedAtUptimeNs: 0
    )
)

var histogram = LatencyHistogram(capacity: min(iterations, 16_384))
var ts: UInt64 = 1_000_000_000

for i in 0..<iterations {
    ts &+= 4_000_000
    let snap: ScrollEventSnapshot
    if i % 3 == 0 {
        snap = ScrollEventSnapshot(
            timestampNs: ts,
            senderID: mx4.registryEntryID,
            isContinuous: true,
            pointAxis2: Int64((i % 2 == 0) ? 4 : -4)
        )
    } else if i % 3 == 1 {
        snap = ScrollEventSnapshot(
            timestampNs: ts,
            senderID: mx4.registryEntryID,
            isContinuous: false,
            lineAxis1: 2
        )
    } else {
        snap = ScrollEventSnapshot(
            timestampNs: ts,
            senderID: 0x9999_9999,
            isContinuous: true,
            pointAxis2: 3
        )
    }

    let start = DispatchTime.now().uptimeNanoseconds
    _ = engine.classify(snap)
    let elapsed = DispatchTime.now().uptimeNanoseconds &- start
    histogram.record(durationNs: elapsed)
}

let summary = histogram.summary()
print("WheelSee deterministic core classifier benchmark (NOT a substitute for physical hardware tap measurement)")
print("iterations=\(iterations) emitted=\(engine.counters.emittedZoom) passedThrough=\(engine.counters.passedThrough)")
print(String(format: "p50=%.4f ms (%llu ns) p95=%.4f ms (%llu ns) p99=%.4f ms (%llu ns) max=%.4f ms (%llu ns)",
             summary.p50Ms, summary.p50Ns,
             summary.p95Ms, summary.p95Ns,
             summary.p99Ms, summary.p99Ns,
             summary.maxMs, summary.maxNs))
