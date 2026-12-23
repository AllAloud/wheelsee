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
    public typealias HIDPPSampleHandler = @Sendable (HIDPPThumbWheelSample) -> Void

    private let lock = UnfairLock()
    private var manager: IOHIDManager?
    private var managerOpenedLive = false
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var running = false
    private var sessionToken: UInt64 = 0
    private var stoppedSemaphore: DispatchSemaphore?
    private var devicesByRegistryID: [UInt64: DeviceFingerprint] = [:]
    private var registryIDByDevicePtr: [UnsafeRawPointer: UInt64] = [:]
    private var hidppSessionsByDevicePtr: [UnsafeRawPointer: HIDPPInterfaceSession] = [:]

    private let onDevicesChanged: DevicesChangedHandler
    private let onRawSample: RawSampleHandler
    private let onHIDPPSample: HIDPPSampleHandler?

    public init(
        onDevicesChanged: @escaping DevicesChangedHandler,
        onRawSample: @escaping RawSampleHandler,
        onHIDPPSample: HIDPPSampleHandler? = nil
    ) {
        self.onDevicesChanged = onDevicesChanged
        self.onRawSample = onRawSample
        self.onHIDPPSample = onHIDPPSample
    }

    deinit {
        stop()
    }

    /// Returns `true` when `IOHIDManager` is actively open and delivering live hot-plug
    /// and raw HID callbacks on its run loop (requires Input Monitoring on modern macOS).
    public var isLiveHIDMonitoring: Bool {
        lock.withLock { running && runLoop != nil }
    }

    /// Re-runs read-only HID++ `IRoot.getFeature(0x2150)` discovery for any unmapped slots
    /// (for example, if a wireless mouse was asleep when WheelSee launched).
    public func rediscoverHIDPPFeatures() {
        let sessions: [HIDPPInterfaceSession] = lock.withLock {
            Array(hidppSessionsByDevicePtr.values)
        }
        for session in sessions {
            session.rediscoverUnmappedSlots()
        }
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
        let token: UInt64? = lock.withLock {
            if running { return nil }
            running = true
            sessionToken &+= 1
            return sessionToken
        }
        guard let myToken = token else { return true }

        let ready = DispatchSemaphore(value: 0)
        let stopped = DispatchSemaphore(value: 0)
        let startSucceeded = LockedBox(false)

        lock.withLock {
            self.stoppedSemaphore = stopped
        }

        let worker = Thread { [weak self] in
            defer { stopped.signal() }
            guard let self else {
                ready.signal()
                return
            }
            guard let rl = CFRunLoopGetCurrent() else {
                self.lock.withLock {
                    if self.sessionToken == myToken {
                        self.running = false
                    }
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
            // Match ONLY Logitech vendor HID++ collections so unrelated Apple/3P 0xFF00
            // vendor interfaces never cause IOHIDManagerOpen to fail.
            let vendorMatch: [String: Any] = [
                kIOHIDVendorIDKey as String: HIDPPPacket.logitechVendorID,
                kIOHIDDeviceUsagePageKey as String: 0xFF00
            ]
            IOHIDManagerSetDeviceMatchingMultiple(mgr, [mouseMatch, pointerMatch, vendorMatch] as CFArray)

            let context = Unmanaged.passUnretained(self).toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, hidDeviceMatchedCallback, context)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, hidDeviceRemovedCallback, context)
            IOHIDManagerRegisterInputValueCallback(mgr, hidInputValueCallback, context)

            IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            let openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            let managerOpened = (openResult == kIOReturnSuccess)
            if !managerOpened {
                // Even if an unrelated mouse/trackpad caused IOHIDManagerOpen to return a
                // partial error (e.g., kIOReturnNotPermitted / kIOReturnExclusiveAccess),
                // populate read-only pointing devices AND attempt to open Logitech HID++
                // collections individually (nonexclusively) so Options+ coexistence stays alive.
                let fallbackDevices = Self.enumerateConnectedPointingDevicesReadOnly()
                self.lock.withLock {
                    if self.sessionToken == myToken {
                        self.devicesByRegistryID.removeAll()
                        for dev in fallbackDevices {
                            self.devicesByRegistryID[dev.registryEntryID] = dev
                        }
                    }
                }
                self.onDevicesChanged(fallbackDevices)
            }

            // Activate inside the run loop itself so stop() called right before CFRunLoopRun()
            // can never be missed and can never leave an orphaned IOHIDManager running.
            CFRunLoopPerformBlock(rl, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
                guard let self else {
                    CFRunLoopStop(rl)
                    ready.signal()
                    return
                }
                let stillActive = self.lock.withLock { self.sessionToken == myToken && self.running }
                if stillActive {
                    var openedAnyHIDPP = false
                    if let existingSet = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> {
                        for dev in existingSet {
                            if managerOpened {
                                self.handleDeviceMatched(dev)
                            } else if HIDPPInterfaceSession.isHIDPPCollection(dev) {
                                if self.attachHIDPPSession(for: dev, openDeviceIndividually: true) {
                                    openedAnyHIDPP = true
                                }
                            }
                        }
                    }
                    if managerOpened || openedAnyHIDPP {
                        startSucceeded.set(true)
                        ready.signal()
                    } else {
                        CFRunLoopStop(rl)
                        startSucceeded.set(false)
                        ready.signal()
                    }
                } else {
                    CFRunLoopStop(rl)
                    startSucceeded.set(false)
                    ready.signal()
                }
            }

            let shouldProceed: Bool = self.lock.withLock {
                guard self.sessionToken == myToken, self.running else {
                    return false
                }
                self.manager = mgr
                self.managerOpenedLive = managerOpened
                self.runLoop = rl
                return true
            }
            guard shouldProceed else {
                if managerOpened {
                    IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
                }
                IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
                startSucceeded.set(false)
                ready.signal()
                return
            }

            CFRunLoopWakeUp(rl)
            CFRunLoopRun()

            let sessionsToInvalidate: [HIDPPInterfaceSession] = self.lock.withLock {
                let sessions = Array(self.hidppSessionsByDevicePtr.values)
                if self.sessionToken == myToken {
                    self.hidppSessionsByDevicePtr.removeAll()
                }
                return sessions
            }
            for session in sessionsToInvalidate {
                session.invalidate()
            }

            if managerOpened {
                IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            self.lock.withLock {
                if self.sessionToken == myToken {
                    self.manager = nil
                    self.managerOpenedLive = false
                    self.runLoop = nil
                    self.thread = nil
                    self.running = false
                    self.devicesByRegistryID.removeAll()
                    self.registryIDByDevicePtr.removeAll()
                    self.hidppSessionsByDevicePtr.removeAll()
                }
            }
        }
        worker.name = "org.allaloud.wheelsee.hid-monitor"
        worker.qualityOfService = QualityOfService.userInteractive
        lock.withLock {
            self.thread = worker
        }
        worker.start()
        if ready.wait(timeout: .now() + 2.0) == .timedOut {
            stop()
            return false
        }
        return startSucceeded.get()
    }

    public func stop() {
        let (rl, stopped, worker): (CFRunLoop?, DispatchSemaphore?, Thread?) = lock.withLock {
            sessionToken &+= 1
            running = false
            let currentRL = runLoop
            let currentStopped = stoppedSemaphore
            let currentWorker = thread
            runLoop = nil
            return (currentRL, currentStopped, currentWorker)
        }
        if let rl {
            CFRunLoopStop(rl)
        }
        if let stopped, Thread.current !== worker {
            _ = stopped.wait(timeout: .now() + 1.0)
        }
    }

    /// Read-only IORegistry pointing-device enumeration that requires neither
    /// `IOHIDManagerOpen` nor Input Monitoring permission (never reads serial numbers).
    public static func enumerateConnectedPointingDevicesReadOnly() -> [DeviceFingerprint] {
        var iterator: io_iterator_t = IO_OBJECT_NULL
        let kr = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOHIDDevice"),
            &iterator
        )
        guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        var results: [DeviceFingerprint] = []
        while true {
            let service = IOIteratorNext(iterator)
            guard service != IO_OBJECT_NULL else { break }
            defer { IOObjectRelease(service) }
            if let fp = buildFingerprintFromService(service) {
                results.append(fp)
            }
        }
        return results.sorted { lhs, rhs in
            if lhs.displayName != rhs.displayName {
                return lhs.displayName < rhs.displayName
            }
            return lhs.registryEntryID < rhs.registryEntryID
        }
    }

    private static func buildFingerprintFromService(_ service: io_service_t) -> DeviceFingerprint? {
        var entryID: UInt64 = 0
        guard IORegistryEntryGetRegistryEntryID(service, &entryID) == KERN_SUCCESS, entryID != 0 else {
            return nil
        }

        let primaryPage = registryIntProperty(service, key: kIOHIDPrimaryUsagePageKey) ?? 0
        let primaryUsage = registryIntProperty(service, key: kIOHIDPrimaryUsageKey) ?? 0
        let isMouseOrPointer = (primaryPage == kHIDPage_GenericDesktop
            && (primaryUsage == kHIDUsage_GD_Mouse || primaryUsage == kHIDUsage_GD_Pointer))
            || registryHasMouseOrPointerUsagePair(service)
        guard isMouseOrPointer else {
            return nil
        }

        let vendorID = registryIntProperty(service, key: kIOHIDVendorIDKey) ?? 0
        let productID = registryIntProperty(service, key: kIOHIDProductIDKey) ?? 0
        let locationID = UInt32(truncatingIfNeeded: registryIntProperty(service, key: kIOHIDLocationIDKey) ?? 0)
        let productName = registryStringProperty(service, key: kIOHIDProductKey) ?? ""
        let manufacturer = registryStringProperty(service, key: kIOHIDManufacturerKey) ?? ""
        let transportRaw = registryStringProperty(service, key: kIOHIDTransportKey) ?? ""
        let builtInFlag = (registryIntProperty(service, key: kIOHIDBuiltInKey) ?? 0) != 0
        let looksLikeTrackpad = productName.lowercased().contains("trackpad")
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
            supportsHorizontalWheel: true,
            isBuiltInOrTrackpad: builtInFlag || looksLikeTrackpad
        )
    }

    private static func registryIntProperty(_ service: io_service_t, key: String) -> Int? {
        guard let raw = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else { return nil }
        return (raw as? NSNumber)?.intValue
    }

    private static func registryStringProperty(_ service: io_service_t, key: String) -> String? {
        guard let raw = IORegistryEntryCreateCFProperty(
            service,
            key as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() else { return nil }
        return raw as? String
    }

    private static func registryHasMouseOrPointerUsagePair(_ service: io_service_t) -> Bool {
        guard let pairs = IORegistryEntryCreateCFProperty(
            service,
            kIOHIDDeviceUsagePairsKey as CFString,
            kCFAllocatorDefault,
            0
        )?.takeRetainedValue() as? [[String: Any]] else {
            return false
        }
        for pair in pairs {
            let page = (pair[kIOHIDDeviceUsagePageKey as String] as? NSNumber)?.intValue ?? 0
            let usage = (pair[kIOHIDDeviceUsageKey as String] as? NSNumber)?.intValue ?? 0
            if page == kHIDPage_GenericDesktop
                && (usage == kHIDUsage_GD_Mouse || usage == kHIDUsage_GD_Pointer) {
                return true
            }
        }
        return false
    }

    @discardableResult
    private func attachHIDPPSession(for device: IOHIDDevice, openDeviceIndividually: Bool) -> Bool {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        guard HIDPPInterfaceSession.isHIDPPCollection(device) else {
            return false
        }
        let vendorID = Self.intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let productID = Self.intProperty(device, key: kIOHIDProductIDKey) ?? 0
        let locationID = UInt32(truncatingIfNeeded: Self.intProperty(device, key: kIOHIDLocationIDKey) ?? 0)
        guard vendorID != 0, productID != 0 else { return false }

        let session = HIDPPInterfaceSession(
            device: device,
            vendorID: vendorID,
            productID: productID,
            locationID: locationID,
            resolveRegistryID: { [weak self] vid, pid, loc in
                guard let self else { return nil }
                return self.lock.withLock {
                    Self.resolveUniqueVendorReportTarget(
                        devices: Array(self.devicesByRegistryID.values),
                        vendorID: vid,
                        productID: pid,
                        locationID: loc
                    )
                }
            },
            onThumbWheelSample: { [weak self] sample in
                self?.onHIDPPSample?(sample)
            }
        )
        let alreadyRegistered: Bool = lock.withLock {
            if hidppSessionsByDevicePtr[UnsafeRawPointer(devPtr)] != nil {
                return true
            }
            hidppSessionsByDevicePtr[UnsafeRawPointer(devPtr)] = session
            return false
        }
        if alreadyRegistered {
            return true
        }
        if !session.registerAndDiscover(openDeviceIndividually: openDeviceIndividually) {
            lock.withLock {
                _ = hidppSessionsByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr))
            }
            return false
        }
        return true
    }

    fileprivate func handleDeviceMatched(_ device: IOHIDDevice) {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let primaryPage = Self.intProperty(device, key: kIOHIDPrimaryUsagePageKey) ?? 0
        if primaryPage >= 0xFF00 {
            let needsIndividualOpen = lock.withLock { !managerOpenedLive }
            _ = attachHIDPPSession(for: device, openDeviceIndividually: needsIndividualOpen)
            return
        }

        guard let fingerprint = Self.buildFingerprint(for: device) else {
            return
        }
        let updatedList: [DeviceFingerprint] = lock.withLock {
            registryIDByDevicePtr[UnsafeRawPointer(devPtr)] = fingerprint.registryEntryID
            devicesByRegistryID[fingerprint.registryEntryID] = fingerprint
            return devicesByRegistryID.values.sorted { $0.displayName < $1.displayName }
        }
        onDevicesChanged(updatedList)
    }

    fileprivate func handleDeviceRemoved(_ device: IOHIDDevice) {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let removedSession: HIDPPInterfaceSession? = lock.withLock {
            hidppSessionsByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr))
        }
        if let session = removedSession {
            session.invalidate()
            return
        }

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

    /// Resolves a vendor-interface input report strictly to a unique non-trackpad device.
    /// Fails open (returns `nil`) when duplicate receivers exist without an unambiguous
    /// non-zero `locationID` match, or when `vendorID`/`productID` are missing.
    internal static func resolveUniqueVendorReportTarget(
        devices: [DeviceFingerprint],
        vendorID: Int,
        productID: Int,
        locationID: UInt32
    ) -> UInt64? {
        guard vendorID != 0, productID != 0 else { return nil }
        let candidates = devices.filter { dev in
            !dev.isBuiltInOrTrackpad && dev.vendorID == vendorID && dev.productID == productID
        }
        guard !candidates.isEmpty else { return nil }
        if candidates.count == 1 {
            // If a non-zero locationID is present on both sides, require them to agree.
            if locationID != 0 && candidates[0].locationID != 0 && candidates[0].locationID != locationID {
                return nil
            }
            return candidates[0].registryEntryID
        }
        // Multiple receivers/devices share this VID/PID: require a unique non-zero locationID.
        guard locationID != 0 else { return nil }
        let exact = candidates.filter { $0.locationID == locationID }
        return exact.count == 1 ? exact[0].registryEntryID : nil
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
