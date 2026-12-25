// Selectively adapted from MXSwipe (https://github.com/mstallone/mxswipe,
// commit d244902979230e2eb5bd5c99169393fdf01ac0d7, Copyright (c) 2026 Matt Stallone, MIT License).
// Strictly nonexclusive and read-only: issues only IRoot.getFeature(0x2150) discovery queries
// with rotating software IDs and decodes 0x2150 thumbwheel notifications in memory.
// Never sends configuration, diversion, haptic, or receiver-register write commands.

import CoreFoundation
import Foundation
import IOKit
import IOKit.hid
import WheelSeeCore

/// Passive, nonexclusive observer for Logitech HID++ 2.0 `0x2150` thumbwheel notifications.
///
/// Design invariants:
/// - Opens only Logitech (`vid=0x046D`) vendor-defined HID++ collections (`usagePage >= 0xFF00`
///   and `maxOutputReportSize >= 20`) with `kIOHIDOptionsTypeNone` (nonexclusive).
/// - Discovers per-slot `(deviceIndex, thumbWheelFeatureIndex)` dynamically via read-only
///   `IRoot.getFeature(0x2150)` using rotating `softwareID` in `0x0B...0x0E`.
/// - Never writes device configuration, never diverts the thumbwheel or Sense Panel, never
///   persists raw report payloads, and never reads serial numbers.
internal final class HIDPPInterfaceSession: @unchecked Sendable {
    private final class PendingDiscovery {
        let deviceIndex: UInt8
        let softwareID: UInt8
        let semaphore = DispatchSemaphore(value: 0)
        var reply: HIDPPPacket?

        init(deviceIndex: UInt8, softwareID: UInt8) {
            self.deviceIndex = deviceIndex
            self.softwareID = softwareID
        }
    }

    let vendorID: Int
    let productID: Int
    let locationID: UInt32
    let isReceiver: Bool

    private let device: IOHIDDevice
    private let buffer: UnsafeMutablePointer<UInt8>
    private let bufferCapacity: Int
    private let discoveryQueue: DispatchQueue
    private let lock = UnfairLock()
    private var pendingDiscovery: PendingDiscovery?
    private var nextSoftwareID: UInt8 = HIDPPPacket.softwareIDRange.lowerBound
    /// Dynamically discovered map of `deviceIndex -> 0x2150 featureIndex`.
    private var thumbWheelFeatureBySlot: [UInt8: UInt8] = [:]
    /// Per-slot throttle timestamp (uptime ns) for lazy discovery retries when a mouse wakes up.
    private var lastDiscoveryAttemptNsBySlot: [UInt8: UInt64] = [:]
    private var deviceOpenedBySession = false
    private var active = true
    private var queuedDiscoverySlots: [UInt8] = []
    private var discoveryRunning = false
    private var slotEpoch: [UInt8: UInt64] = [:]

    private let resolveRegistryID: @Sendable (Int, Int, UInt32) -> UInt64?
    private let onThumbWheelSample: @Sendable (HIDPPThumbWheelSample) -> Void
    private let onSlotLinkChanged: (@Sendable (UInt64, UInt8, Bool) -> Void)?

    static func isHIDPPCollection(_ device: IOHIDDevice) -> Bool {
        let vendorID = (IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? NSNumber)?.intValue ?? 0
        let primaryPage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? NSNumber)?.intValue ?? 0
        let maxOut = (IOHIDDeviceGetProperty(device, kIOHIDMaxOutputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 0
        return vendorID == HIDPPPacket.logitechVendorID && primaryPage >= 0xFF00 && maxOut >= 20
    }

    init(
        device: IOHIDDevice,
        vendorID: Int,
        productID: Int,
        locationID: UInt32,
        resolveRegistryID: @escaping @Sendable (Int, Int, UInt32) -> UInt64?,
        onThumbWheelSample: @escaping @Sendable (HIDPPThumbWheelSample) -> Void,
        onSlotLinkChanged: (@Sendable (UInt64, UInt8, Bool) -> Void)? = nil
    ) {
        self.device = device
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.isReceiver = (productID == HIDPPPacket.boltReceiverProductID)
        let maxIn = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? NSNumber)?.intValue ?? 64
        self.bufferCapacity = max(64, maxIn)
        self.buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: self.bufferCapacity)
        self.buffer.initialize(repeating: 0, count: self.bufferCapacity)
        self.discoveryQueue = DispatchQueue(
            label: "org.allaloud.wheelsee.hidpp-discovery.\(locationID)",
            qos: .utility
        )
        self.resolveRegistryID = resolveRegistryID
        self.onThumbWheelSample = onThumbWheelSample
        self.onSlotLinkChanged = onSlotLinkChanged
    }

    deinit {
        invalidate()
        buffer.deinitialize(count: bufferCapacity)
        buffer.deallocate()
    }

    @discardableResult
    func registerAndDiscover(openDeviceIndividually: Bool = false) -> Bool {
        if openDeviceIndividually {
            let openRes = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard openRes == kIOReturnSuccess else {
                return false
            }
            deviceOpenedBySession = true
            if let rl = CFRunLoopGetCurrent() {
                IOHIDDeviceScheduleWithRunLoop(device, rl, CFRunLoopMode.defaultMode.rawValue)
            }
        }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            buffer,
            bufferCapacity,
            hidppInputReportCallback,
            ctx
        )
        triggerDiscovery(slots: isReceiver ? [1, 2, 3, 4, 5, 6] : [0xFF, 1, 2, 3, 4, 5, 6])
        return true
    }

    func invalidate() {
        let (pendingToWake, wasOpened): (PendingDiscovery?, Bool) = lock.withLock {
            active = false
            thumbWheelFeatureBySlot.removeAll()
            lastDiscoveryAttemptNsBySlot.removeAll()
            queuedDiscoverySlots.removeAll()
            slotEpoch.removeAll()
            let p = pendingDiscovery
            pendingDiscovery = nil
            let opened = deviceOpenedBySession
            deviceOpenedBySession = false
            return (p, opened)
        }
        pendingToWake?.semaphore.signal()
        IOHIDDeviceRegisterInputReportCallback(device, buffer, 0, nil, nil)
        if wasOpened {
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    func rediscoverUnmappedSlots() {
        triggerDiscovery(slots: isReceiver ? [1, 2, 3, 4, 5, 6] : [0xFF, 1, 2, 3, 4, 5, 6])
    }

    /// Coalesce overlapping discovery requests. An actually active slot moves
    /// to the front, behind at most the one query already in progress.
    func triggerDiscovery(slots: [UInt8], priority: Bool = false) {
        let startWorker: Bool = lock.withLock {
            guard active else { return false }
            for slot in slots where thumbWheelFeatureBySlot[slot] == nil {
                if let existing = queuedDiscoverySlots.firstIndex(of: slot) {
                    if priority {
                        queuedDiscoverySlots.remove(at: existing)
                        queuedDiscoverySlots.insert(slot, at: 0)
                    }
                } else if pendingDiscovery?.deviceIndex != slot {
                    if priority { queuedDiscoverySlots.insert(slot, at: 0) }
                    else { queuedDiscoverySlots.append(slot) }
                }
            }
            guard !discoveryRunning, !queuedDiscoverySlots.isEmpty else { return false }
            discoveryRunning = true
            return true
        }
        guard startWorker else { return }
        discoveryQueue.async { [weak self] in self?.drainDiscoveryQueue() }
    }

    private func drainDiscoveryQueue() {
        while true {
            let next: (UInt8, UInt64)? = lock.withLock {
                guard active else {
                    discoveryRunning = false
                    return nil
                }
                while !queuedDiscoverySlots.isEmpty {
                    let slot = queuedDiscoverySlots.removeFirst()
                    if thumbWheelFeatureBySlot[slot] == nil {
                        return (slot, slotEpoch[slot, default: 0])
                    }
                }
                discoveryRunning = false
                return nil
            }
            guard let (slot, epoch) = next else { return }
            // One bounded read-only query. A waking target is prioritized over
            // the remaining inactive receiver slots.
            if let feature = queryThumbWheelFeatureIndexReadOnly(deviceIndex: slot, timeout: 1.2) {
                lock.withLock {
                    if active && slotEpoch[slot, default: 0] == epoch {
                        thumbWheelFeatureBySlot[slot] = feature
                    }
                }
            }
        }
    }

    /// Issues ONE strictly read-only `IRoot.getFeature(0x2150)` query with a rotating
    /// `softwareID` in `0x0B...0x0E` and waits for the matching reply.
    private func queryThumbWheelFeatureIndexReadOnly(deviceIndex: UInt8, timeout: TimeInterval) -> UInt8? {
        let swID: UInt8 = lock.withLock {
            let current = nextSoftwareID
            nextSoftwareID = current == HIDPPPacket.softwareIDRange.upperBound
                ? HIDPPPacket.softwareIDRange.lowerBound
                : current + 1
            return current
        }

        let pending = PendingDiscovery(deviceIndex: deviceIndex, softwareID: swID)
        let installed: Bool = lock.withLock {
            guard active, pendingDiscovery == nil else { return false }
            pendingDiscovery = pending
            return true
        }
        guard installed else { return nil }
        defer {
            lock.withLock {
                if pendingDiscovery === pending {
                    pendingDiscovery = nil
                }
            }
        }

        let requestData = HIDPPPacket.readOnlyGetFeatureRequest(
            deviceIndex: deviceIndex,
            featureID: HIDPPPacket.thumbWheelFeatureID,
            softwareID: swID
        )
        let sendResult: IOReturn = requestData.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self), raw.count == HIDPPPacket.longReportLength else {
                return kIOReturnBadArgument
            }
            return IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeOutput,
                CFIndex(HIDPPPacket.longReportID),
                base,
                raw.count
            )
        }
        guard sendResult == kIOReturnSuccess else {
            return nil
        }

        guard pending.semaphore.wait(timeout: .now() + timeout) == .success else {
            return nil
        }
        let reply = lock.withLock { pending.reply }
        return reply?.discoveredFeatureIndex
    }

    fileprivate func handleInputReport(reportID: UInt32, bytes: UnsafeBufferPointer<UInt8>) {
        guard let packet = HIDPPPacket.parse(bytes, reportID: reportID) else { return }

        // 1. Check if this packet answers our own in-flight read-only IRoot.getFeature(0x2150) query.
        let matchedPending: PendingDiscovery? = lock.withLock {
            guard let pending = pendingDiscovery,
                  packet.answersReadOnlyGetFeature(
                    deviceIndex: pending.deviceIndex,
                    softwareID: pending.softwareID
                  ) else {
                return nil
            }
            pending.reply = packet
            return pending
        }
        if let matchedPending {
            matchedPending.semaphore.signal()
            return
        }

        // 2. Receiver wireless link-change notification (0x41): ALWAYS invalidate cached slot
        //    mapping on link down or link up so stale mappings are never reused, then rediscover
        //    read-only when the link is established.
        if packet.isDeviceConnectionNotification {
            let linkUp = packet.reportsEstablishedLink
            let (wasActive, pendingToWake): (Bool, PendingDiscovery?) = lock.withLock {
                thumbWheelFeatureBySlot.removeValue(forKey: packet.deviceIndex)
                lastDiscoveryAttemptNsBySlot.removeValue(forKey: packet.deviceIndex)
                slotEpoch[packet.deviceIndex, default: 0] &+= 1
                let pending = pendingDiscovery?.deviceIndex == packet.deviceIndex ? pendingDiscovery : nil
                if pending != nil { pendingDiscovery = nil }
                return (active, pending)
            }
            pendingToWake?.semaphore.signal()
            if let regID = resolveRegistryID(vendorID, productID, locationID), regID != 0 {
                onSlotLinkChanged?(regID, packet.deviceIndex, linkUp)
            }
            if wasActive && linkUp {
                triggerDiscovery(slots: [packet.deviceIndex], priority: true)
            }
            return
        }

        // 3. Strictly decode ONLY genuine 0x2150 thumbwheel notifications (softwareID == 0,
        //    function == 0) for a dynamically discovered (deviceIndex, featureIndex) pair.
        //    If a device-pushed notification arrives from a slot not yet mapped (e.g., mouse
        //    was asleep at launch), trigger a throttled read-only IRoot.getFeature(0x2150) query.
        let expectedFeatureIndex: UInt8? = lock.withLock {
            guard active else { return nil }
            return thumbWheelFeatureBySlot[packet.deviceIndex]
        }
        guard let expectedFeatureIndex else {
            if packet.softwareID == 0 && packet.function == 0 && packet.deviceIndex != 0 {
                let nowNs = DispatchTime.now().uptimeNanoseconds
                let shouldRetry: Bool = lock.withLock {
                    guard active else { return false }
                    let last = lastDiscoveryAttemptNsBySlot[packet.deviceIndex] ?? 0
                    if nowNs >= last && nowNs - last >= 1_250_000_000 {
                        lastDiscoveryAttemptNsBySlot[packet.deviceIndex] = nowNs
                        return true
                    }
                    return false
                }
                if shouldRetry {
                    triggerDiscovery(slots: [packet.deviceIndex], priority: true)
                }
            }
            return
        }
        guard let report = HIDPPThumbWheelReport(
            packet: packet,
            expectedDeviceIndex: packet.deviceIndex,
            expectedFeatureIndex: expectedFeatureIndex
        ) else {
            return
        }

        guard let regID = resolveRegistryID(vendorID, productID, locationID), regID != 0 else {
            return
        }

        let sample = HIDPPThumbWheelSample(
            timestampNs: DispatchTime.now().uptimeNanoseconds,
            registryEntryID: regID,
            deviceIndex: report.deviceIndex,
            featureIndex: report.featureIndex,
            delta: report.delta,
            state: report.state
        )
        onThumbWheelSample(sample)
    }
}

private func hidppInputReportCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ type: IOHIDReportType,
    _ reportID: UInt32,
    _ report: UnsafeMutablePointer<UInt8>,
    _ reportLength: CFIndex
) {
    guard result == kIOReturnSuccess,
          type == kIOHIDReportTypeInput,
          reportLength > 0,
          let context else {
        return
    }
    let session = Unmanaged<HIDPPInterfaceSession>.fromOpaque(context).takeUnretainedValue()
    let buffer = UnsafeBufferPointer(start: report, count: Int(reportLength))
    session.handleInputReport(reportID: reportID, bytes: buffer)
}
