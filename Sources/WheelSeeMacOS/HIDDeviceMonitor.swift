import CoreFoundation
import Foundation
import IOKit
import IOKit.hid
import WheelSeeCore

/// Nonexclusive IOHIDManager observer that discovers pointing devices, caches non-PII
/// metadata outside the hot event-tap callback, and records raw horizontal/vertical
/// wheel ticks for bounded correlation when vendor drivers strip CGEvent sender IDs.
///
/// Guarantees:
/// - Opens IOHIDManager strictly with `kIOHIDOptionsTypeNone` (nonexclusive, never seizes).
/// - Never queries or logs hardware serial numbers.
/// - Runs on its own dedicated CFRunLoop thread so hot CGEventTap callbacks never block.
public final class HIDDeviceMonitor: @unchecked Sendable {
    public typealias DevicesChangedHandler = @Sendable ([DeviceFingerprint]) -> Void
    public typealias RawSampleHandler = @Sendable (RawHIDWheelSample) -> Void

    private let lock = UnfairLock()
    private var manager: IOHIDManager?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var running = false
    private var devicesByRegistryID: [UInt64: DeviceFingerprint] = [:]
    private var registryIDByDevicePtr: [UnsafeRawPointer: UInt64] = [:]

    private let onDevicesChanged: DevicesChangedHandler
    private let onRawSample: RawSampleHandler

    public init(
        onDevicesChanged: @escaping DevicesChangedHandler,
        onRawSample: @escaping RawSampleHandler
    ) {
        self.onDevicesChanged = onDevicesChanged
        self.onRawSample = onRawSample
    }

    deinit {
        stop()
    }

    public func currentDevices() -> [DeviceFingerprint] {
        lock.withLock {
            devicesByRegistryID.values.sorted { lhs, rhs in
                if lhs.displayName != rhs.displayName {
                    return lhs.displayName < rhs.displayName
                }
                return lhs.registryEntryID < rhs.registryEntryID
            }
        }
    }

    @discardableResult
    public func start() -> Bool {
        let alreadyRunning = lock.withLock { () -> Bool in
            if running { return true }
            running = true
            return false
        }
        if alreadyRunning { return true }

        let ready = DispatchSemaphore(value: 0)
        let startSucceeded = LockedBox(false)

        let worker = Thread { [weak self] in
            guard let self else {
                ready.signal()
                return
            }
            guard let rl = CFRunLoopGetCurrent() else {
                self.lock.withLock {
                    self.running = false
                }
                startSucceeded.set(false)
                ready.signal()
                return
            }
            let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

            let mouseMatch: [String: Any] = [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Mouse
            ]
            let pointerMatch: [String: Any] = [
                kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
                kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Pointer
            ]
            IOHIDManagerSetDeviceMatchingMultiple(mgr, [mouseMatch, pointerMatch] as CFArray)

            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, hidDeviceMatchedCallback, context)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, hidDeviceRemovedCallback, context)
            IOHIDManagerRegisterInputValueCallback(mgr, hidInputValueCallback, context)

            IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            let openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            if openResult != kIOReturnSuccess {
                IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
                self.lock.withLock {
                    self.running = false
                }
                startSucceeded.set(false)
                ready.signal()
                return
            }

            self.lock.withLock {
                self.manager = mgr
                self.runLoop = rl
            }

            // Snapshot already-connected devices immediately.
            if let existingSet = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> {
                for dev in existingSet {
                    self.handleDeviceMatched(dev)
                }
            }

            startSucceeded.set(true)
            ready.signal()
            CFRunLoopRun()

            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            self.lock.withLock {
                self.manager = nil
                self.runLoop = nil
                self.thread = nil
                self.running = false
                self.devicesByRegistryID.removeAll()
                self.registryIDByDevicePtr.removeAll()
            }
        }
        worker.name = "org.allaloud.wheelsee.hid-monitor"
        worker.qualityOfService = QualityOfService.userInteractive
        lock.withLock {
            self.thread = worker
        }
        worker.start()
        _ = ready.wait(timeout: .now() + 2.0)
        return startSucceeded.get()
    }

    public func stop() {
        let rl: CFRunLoop? = lock.withLock {
            running = false
            return runLoop
        }
        if let rl {
            CFRunLoopStop(rl)
        }
    }

    fileprivate func handleDeviceMatched(_ device: IOHIDDevice) {
        guard let fingerprint = Self.buildFingerprint(for: device) else {
            return
        }
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let updatedList: [DeviceFingerprint] = lock.withLock {
            registryIDByDevicePtr[UnsafeRawPointer(devPtr)] = fingerprint.registryEntryID
            devicesByRegistryID[fingerprint.registryEntryID] = fingerprint
            return devicesByRegistryID.values.sorted { $0.displayName < $1.displayName }
        }
        onDevicesChanged(updatedList)
    }

    fileprivate func handleDeviceRemoved(_ device: IOHIDDevice) {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let updatedList: [DeviceFingerprint]? = lock.withLock {
            guard let regID = registryIDByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr)) else {
                return nil
            }
            devicesByRegistryID.removeValue(forKey: regID)
            return devicesByRegistryID.values.sorted { $0.displayName < $1.displayName }
        }
        if let updatedList {
            onDevicesChanged(updatedList)
        }
    }

    fileprivate func handleInputValue(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        let usagePage = IOHIDElementGetUsagePage(element)
        let usage = IOHIDElementGetUsage(element)

        let axis: HIDWheelAxis
        if usagePage == UInt32(kHIDPage_Consumer) && usage == UInt32(kHIDUsage_Csmr_ACPan) {
            axis = .horizontal
        } else if usagePage == UInt32(kHIDPage_GenericDesktop) && usage == UInt32(kHIDUsage_GD_Wheel) {
            axis = .vertical
        } else {
            return
        }

        let delta = Int64(IOHIDValueGetIntegerValue(value))
        guard delta != 0 else { return }

        let device = IOHIDElementGetDevice(element)
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let registryID: UInt64? = lock.withLock {
            registryIDByDevicePtr[UnsafeRawPointer(devPtr)]
        }
        guard let registryID, registryID != 0 else { return }

        let sample = RawHIDWheelSample(
            timestampNs: DispatchTime.now().uptimeNanoseconds,
            registryEntryID: registryID,
            axis: axis,
            rawDelta: delta
        )
        onRawSample(sample)
    }

    private static func buildFingerprint(for device: IOHIDDevice) -> DeviceFingerprint? {
        let service = IOHIDDeviceGetService(device)
        guard service != IO_OBJECT_NULL else {
            return nil
        }
        var entryID: UInt64 = 0
        let kr = IORegistryEntryGetRegistryEntryID(service, &entryID)
        guard kr == KERN_SUCCESS, entryID != 0 else {
            return nil
        }

        let vendorID = intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let productID = intProperty(device, key: kIOHIDProductIDKey) ?? 0
        let locationID = UInt32(truncatingIfNeeded: intProperty(device, key: kIOHIDLocationIDKey) ?? 0)
        let productName = stringProperty(device, key: kIOHIDProductKey) ?? ""
        let manufacturer = stringProperty(device, key: kIOHIDManufacturerKey) ?? ""
        let transportRaw = stringProperty(device, key: kIOHIDTransportKey) ?? ""
        let builtInFlag = (intProperty(device, key: kIOHIDBuiltInKey) ?? 0) != 0
        let looksLikeTrackpad = productName.lowercased().contains("trackpad")
        let hasHorizontalWheel = deviceSupportsHorizontalPan(device)
        let senderRegistryIDs = collectEventServiceSenderIDs(for: service, rootEntryID: entryID)

        return DeviceFingerprint(
            registryEntryID: entryID,
            senderRegistryIDs: senderRegistryIDs,
            vendorID: vendorID,
            productID: productID,
            locationID: locationID,
            productName: productName,
            manufacturer: manufacturer,
            transportRaw: transportRaw,
            supportsHorizontalWheel: hasHorizontalWheel,
            isBuiltInOrTrackpad: builtInFlag || looksLikeTrackpad
        )
    }

    /// Walks the IORegistry subtree under `service` off the hot path to collect
    /// descendant `IOHIDEventService` entry IDs (e.g., DriverKit `AppleUserHIDEventDriver`),
    /// which macOS reports as `IOHIDEventGetSenderID` on scroll `CGEvent`s.
    private static func collectEventServiceSenderIDs(
        for service: io_service_t,
        rootEntryID: UInt64
    ) -> Set<UInt64> {
        var ids: Set<UInt64> = [rootEntryID]
        var iterator: io_iterator_t = IO_OBJECT_NULL
        let kr = IORegistryEntryCreateIterator(
            service,
            kIOServicePlane,
            IOOptionBits(kIORegistryIterateRecursively),
            &iterator
        )
        guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else {
            return ids
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let child = IOIteratorNext(iterator)
            guard child != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(child) }
            if isHIDEventService(child) {
                var childID: UInt64 = 0
                if IORegistryEntryGetRegistryEntryID(child, &childID) == KERN_SUCCESS, childID != 0 {
                    ids.insert(childID)
                }
            }
        }
        return ids
    }

    private static func isHIDEventService(_ entry: io_registry_entry_t) -> Bool {
        if IOObjectConformsTo(entry, "IOHIDEventService") != 0 {
            return true
        }
        // DriverKit HID event services (e.g., AppleUserHIDEventService) publish their
        // user-space class hierarchy in the "IOUserClasses" IORegistry property.
        if let raw = IORegistryEntryCreateCFProperty(
            entry,
            "IOUserClasses" as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? [String] {
            if raw.contains("IOHIDEventService") || raw.contains("IOUserHIDEventService") {
                return true
            }
        }
        return false
    }

    private static func intProperty(_ device: IOHIDDevice, key: String) -> Int? {
        guard let raw = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return (raw as? NSNumber)?.intValue
    }

    private static func stringProperty(_ device: IOHIDDevice, key: String) -> String? {
        guard let raw = IOHIDDeviceGetProperty(device, key as CFString) else { return nil }
        return raw as? String
    }

    private static func deviceSupportsHorizontalPan(_ device: IOHIDDevice) -> Bool {
        guard let elements = IOHIDDeviceCopyMatchingElements(
            device,
            nil,
            IOOptionBits(kIOHIDOptionsTypeNone)
        ) as? [IOHIDElement] else {
            return false
        }
        for element in elements {
            if IOHIDElementGetUsagePage(element) == UInt32(kHIDPage_Consumer)
                && IOHIDElementGetUsage(element) == UInt32(kHIDUsage_Csmr_ACPan) {
                return true
            }
        }
        return false
    }
}

private func hidDeviceMatchedCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ device: IOHIDDevice
) {
    guard let context else { return }
    let monitor = Unmanaged<HIDDeviceMonitor>.fromOpaque(context).takeUnretainedValue()
    monitor.handleDeviceMatched(device)
}

private func hidDeviceRemovedCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ device: IOHIDDevice
) {
    guard let context else { return }
    let monitor = Unmanaged<HIDDeviceMonitor>.fromOpaque(context).takeUnretainedValue()
    monitor.handleDeviceRemoved(device)
}

private func hidInputValueCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ value: IOHIDValue
) {
    guard let context else { return }
    let monitor = Unmanaged<HIDDeviceMonitor>.fromOpaque(context).takeUnretainedValue()
    monitor.handleInputValue(value)
}
