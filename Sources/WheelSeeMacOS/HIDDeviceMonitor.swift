import CoreFoundation
import Foundation
import IOKit
import IOKit.hid
import IOKit.hidsystem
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
    public typealias HIDPPSlotLinkChangedHandler = @Sendable (UInt64, UInt8, Bool) -> Void

    /// Exclusive per-generation owner of IOHIDManager resources, device maps, and callbacks.
    /// Guarantees an old stopping worker thread can NEVER mutate or invalidate a newer session.
    fileprivate final class MonitorSession: @unchecked Sendable {
        let generation: UInt64
        weak var monitor: HIDDeviceMonitor?
        let lock = UnfairLock()
        var manager: IOHIDManager?
        var managerOpenedLive = false
        var runLoop: CFRunLoop?
        var thread: Thread?
        var stoppedSemaphore = DispatchSemaphore(value: 0)
        var active = true
        var devicesByRegistryID: [UInt64: DeviceFingerprint] = [:]
        var registryIDByDevicePtr: [UnsafeRawPointer: UInt64] = [:]
        var hidppSessionsByDevicePtr: [UnsafeRawPointer: HIDPPInterfaceSession] = [:]

        init(generation: UInt64, monitor: HIDDeviceMonitor) {
            self.generation = generation
            self.monitor = monitor
        }

        var isLive: Bool {
            lock.withLock { active && runLoop != nil && (managerOpenedLive || !hidppSessionsByDevicePtr.isEmpty) }
        }

        func currentDevices() -> [DeviceFingerprint] {
            lock.withLock {
                devicesByRegistryID.values.sorted { lhs, rhs in
                    if lhs.displayName != rhs.displayName {
                        return lhs.displayName < rhs.displayName
                    }
                    return lhs.registryEntryID < rhs.registryEntryID
                }
            }
        }

        func rediscoverHIDPPFeatures() {
            let sessions: [HIDPPInterfaceSession] = lock.withLock {
                active ? Array(hidppSessionsByDevicePtr.values) : []
            }
            for s in sessions {
                s.rediscoverUnmappedSlots()
            }
        }

        func stop() {
            let (rl, worker, stopped): (CFRunLoop?, Thread?, DispatchSemaphore) = lock.withLock {
                active = false
                let currentRL = runLoop
                let currentWorker = thread
                runLoop = nil
                return (currentRL, currentWorker, stoppedSemaphore)
            }
            if let rl {
                CFRunLoopStop(rl)
            }
            if worker != nil && Thread.current !== worker {
                _ = stopped.wait(timeout: .now() + 1.0)
            }
        }
    }

    private let lock = UnfairLock()
    private var generation: UInt64 = 0
    private var activeSession: MonitorSession?
    private var cachedFallbackDevices: [DeviceFingerprint] = []

    private let onDevicesChanged: DevicesChangedHandler
    private let onRawSample: RawSampleHandler
    private let onHIDPPSample: HIDPPSampleHandler?
    private let onHIDPPSlotLinkChanged: HIDPPSlotLinkChangedHandler?

    public init(
        onDevicesChanged: @escaping DevicesChangedHandler,
        onRawSample: @escaping RawSampleHandler,
        onHIDPPSample: HIDPPSampleHandler? = nil,
        onHIDPPSlotLinkChanged: HIDPPSlotLinkChangedHandler? = nil
    ) {
        self.onDevicesChanged = onDevicesChanged
        self.onRawSample = onRawSample
        self.onHIDPPSample = onHIDPPSample
        self.onHIDPPSlotLinkChanged = onHIDPPSlotLinkChanged
    }

    deinit {
        stop()
    }

    /// Returns `true` when `IOHIDManager` (or individual Logitech HID++ session) is actively
    /// open and delivering live callbacks on its current generation's run loop.
    public var isLiveHIDMonitoring: Bool {
        let session = lock.withLock { activeSession }
        return session?.isLive ?? false
    }

    internal var currentGenerationForTesting: UInt64 {
        lock.withLock { generation }
    }

    fileprivate func isCurrentSession(_ session: MonitorSession) -> Bool {
        lock.withLock { activeSession === session }
    }

    /// Re-runs read-only HID++ `IRoot.getFeature(0x2150)` discovery for any unmapped slots
    /// (for example, if a wireless mouse was asleep when WheelSee launched).
    public func rediscoverHIDPPFeatures() {
        let session = lock.withLock { activeSession }
        session?.rediscoverHIDPPFeatures()
    }

    public func currentDevices() -> [DeviceFingerprint] {
        let (session, fallback): (MonitorSession?, [DeviceFingerprint]) = lock.withLock {
            (activeSession, cachedFallbackDevices)
        }
        if let session, session.isLive {
            // The empty live set is meaningful after removal. Never resurrect a
            // stale fallback fingerprint and accidentally re-arm a disconnected mouse.
            return session.currentDevices()
        }
        return fallback
    }

    @discardableResult
    public func start() -> Bool {
        // IOHIDManagerOpen can request privacy access implicitly. Background
        // discovery must never use it when this process has not been granted access.
        guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
            stop()
            let devices = Self.enumerateConnectedPointingDevicesReadOnly()
            lock.withLock { cachedFallbackDevices = devices }
            onDevicesChanged(devices)
            return false
        }
        let newSession: MonitorSession? = lock.withLock {
            if let existing = activeSession, existing.isLive {
                return nil
            }
            generation &+= 1
            let session = MonitorSession(generation: generation, monitor: self)
            activeSession = session
            return session
        }
        guard let session = newSession else { return true }

        let ready = DispatchSemaphore(value: 0)
        let startSucceeded = LockedBox(false)
        let retainedSession = Unmanaged.passRetained(session)

        let worker = Thread { [weak self] in
            defer {
                session.stoppedSemaphore.signal()
                retainedSession.release()
            }
            guard let self else {
                ready.signal()
                return
            }
            guard let rl = CFRunLoopGetCurrent() else {
                session.lock.withLock { session.active = false }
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

            let context = retainedSession.toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, hidDeviceMatchedCallback, context)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, hidDeviceRemovedCallback, context)
            IOHIDManagerRegisterInputValueCallback(mgr, hidInputValueCallback, context)

            IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            let openResult = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            let managerOpened = (openResult == kIOReturnSuccess)
            if !managerOpened {
                let fallbackDevices = Self.enumerateConnectedPointingDevicesReadOnly()
                session.lock.withLock {
                    session.devicesByRegistryID.removeAll()
                    for dev in fallbackDevices {
                        session.devicesByRegistryID[dev.registryEntryID] = dev
                    }
                }
                if self.isCurrentSession(session) {
                    self.lock.withLock { self.cachedFallbackDevices = fallbackDevices }
                    self.onDevicesChanged(fallbackDevices)
                }
            }

            // Activate inside the run loop itself so stop() called right before CFRunLoopRun()
            // can never be missed and can never leave an orphaned IOHIDManager running.
            CFRunLoopPerformBlock(rl, CFRunLoopMode.defaultMode.rawValue) { [weak self] in
                guard let self else {
                    CFRunLoopStop(rl)
                    ready.signal()
                    return
                }
                let stillActive = session.lock.withLock { session.active } && self.isCurrentSession(session)
                if stillActive {
                    var openedAnyHIDPP = false
                    if let existingSet = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> {
                        for dev in existingSet {
                            if managerOpened {
                                self.handleDeviceMatched(dev, in: session)
                            } else if HIDPPInterfaceSession.isHIDPPCollection(dev) {
                                if self.attachHIDPPSession(for: dev, in: session, openDeviceIndividually: true) {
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

            let shouldProceed: Bool = session.lock.withLock {
                guard session.active else { return false }
                session.manager = mgr
                session.managerOpenedLive = managerOpened
                session.runLoop = rl
                return true
            }
            guard shouldProceed && self.isCurrentSession(session) else {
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

            let sessionsToInvalidate: [HIDPPInterfaceSession] = session.lock.withLock {
                let list = Array(session.hidppSessionsByDevicePtr.values)
                session.hidppSessionsByDevicePtr.removeAll()
                return list
            }
            for hidppSession in sessionsToInvalidate {
                hidppSession.invalidate()
            }

            if managerOpened {
                IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            }
            IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
            session.lock.withLock {
                session.manager = nil
                session.managerOpenedLive = false
                session.runLoop = nil
                session.thread = nil
                session.active = false
                session.devicesByRegistryID.removeAll()
                session.registryIDByDevicePtr.removeAll()
                session.hidppSessionsByDevicePtr.removeAll()
            }
            self.lock.withLock {
                if self.activeSession === session {
                    self.activeSession = nil
                }
            }
        }
        worker.name = "org.allaloud.wheelsee.hid-monitor.\(session.generation)"
        worker.qualityOfService = QualityOfService.userInteractive
        session.lock.withLock {
            session.thread = worker
        }
        worker.start()
        if ready.wait(timeout: .now() + 2.0) == .timedOut {
            cancelSession(session)
            return false
        }
        return startSucceeded.get()
    }

    private func cancelSession(_ session: MonitorSession) {
        lock.withLock {
            if activeSession === session {
                activeSession = nil
            }
        }
        session.stop()
    }

    public func stop() {
        let oldSession: MonitorSession? = lock.withLock {
            generation &+= 1
            let current = activeSession
            activeSession = nil
            return current
        }
        oldSession?.stop()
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
    private func attachHIDPPSession(
        for device: IOHIDDevice,
        in monitorSession: MonitorSession,
        openDeviceIndividually: Bool
    ) -> Bool {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        guard HIDPPInterfaceSession.isHIDPPCollection(device) else {
            return false
        }
        let vendorID = Self.intProperty(device, key: kIOHIDVendorIDKey) ?? 0
        let productID = Self.intProperty(device, key: kIOHIDProductIDKey) ?? 0
        let locationID = UInt32(truncatingIfNeeded: Self.intProperty(device, key: kIOHIDLocationIDKey) ?? 0)
        guard vendorID != 0, productID != 0 else { return false }

        let hidppSession = HIDPPInterfaceSession(
            device: device,
            vendorID: vendorID,
            productID: productID,
            locationID: locationID,
            resolveRegistryID: { [weak monitorSession] vid, pid, loc in
                guard let monitorSession else { return nil }
                return monitorSession.lock.withLock {
                    guard monitorSession.active else { return nil }
                    return Self.resolveUniqueVendorReportTarget(
                        devices: Array(monitorSession.devicesByRegistryID.values),
                        vendorID: vid,
                        productID: pid,
                        locationID: loc
                    )
                }
            },
            onThumbWheelSample: { [weak self, weak monitorSession] sample in
                guard let self, let monitorSession, self.isCurrentSession(monitorSession) else { return }
                self.onHIDPPSample?(sample)
            },
            onSlotLinkChanged: { [weak self, weak monitorSession] regID, slot, linkUp in
                guard let self, let monitorSession, self.isCurrentSession(monitorSession) else { return }
                self.onHIDPPSlotLinkChanged?(regID, slot, linkUp)
            }
        )
        let alreadyRegistered: Bool = monitorSession.lock.withLock {
            guard monitorSession.active else { return true }
            if monitorSession.hidppSessionsByDevicePtr[UnsafeRawPointer(devPtr)] != nil {
                return true
            }
            monitorSession.hidppSessionsByDevicePtr[UnsafeRawPointer(devPtr)] = hidppSession
            return false
        }
        if alreadyRegistered {
            return true
        }
        if !hidppSession.registerAndDiscover(openDeviceIndividually: openDeviceIndividually) {
            monitorSession.lock.withLock {
                _ = monitorSession.hidppSessionsByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr))
            }
            return false
        }
        return true
    }

    fileprivate func handleDeviceMatched(_ device: IOHIDDevice, in session: MonitorSession) {
        guard isCurrentSession(session) else { return }
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let primaryPage = Self.intProperty(device, key: kIOHIDPrimaryUsagePageKey) ?? 0
        if primaryPage >= 0xFF00 {
            let needsIndividualOpen = session.lock.withLock { !session.managerOpenedLive }
            _ = attachHIDPPSession(for: device, in: session, openDeviceIndividually: needsIndividualOpen)
            return
        }

        guard let fingerprint = Self.buildFingerprint(for: device) else {
            return
        }
        let updatedList: [DeviceFingerprint]? = session.lock.withLock {
            guard session.active else { return nil }
            session.registryIDByDevicePtr[UnsafeRawPointer(devPtr)] = fingerprint.registryEntryID
            session.devicesByRegistryID[fingerprint.registryEntryID] = fingerprint
            return session.devicesByRegistryID.values.sorted { $0.displayName < $1.displayName }
        }
        if let updatedList, isCurrentSession(session) {
            onDevicesChanged(updatedList)
        }
    }

    fileprivate func handleDeviceRemoved(_ device: IOHIDDevice, in session: MonitorSession) {
        let devPtr = Unmanaged.passUnretained(device).toOpaque()
        let removedSession: HIDPPInterfaceSession? = session.lock.withLock {
            session.hidppSessionsByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr))
        }
        if let hidppSession = removedSession {
            hidppSession.invalidate()
            return
        }

        let updatedList: [DeviceFingerprint]? = session.lock.withLock {
            guard let regID = session.registryIDByDevicePtr.removeValue(forKey: UnsafeRawPointer(devPtr)) else {
                return nil
            }
            session.devicesByRegistryID.removeValue(forKey: regID)
            guard session.active else { return nil }
            return session.devicesByRegistryID.values.sorted { $0.displayName < $1.displayName }
        }
        if let updatedList, isCurrentSession(session) {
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

    fileprivate func handleInputValue(_ value: IOHIDValue, in session: MonitorSession) {
        guard isCurrentSession(session) else { return }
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
        let registryID: UInt64? = session.lock.withLock {
            session.active ? session.registryIDByDevicePtr[UnsafeRawPointer(devPtr)] : nil
        }
        guard let registryID, registryID != 0, isCurrentSession(session) else { return }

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
    let session = Unmanaged<HIDDeviceMonitor.MonitorSession>.fromOpaque(context).takeUnretainedValue()
    session.monitor?.handleDeviceMatched(device, in: session)
}

private func hidDeviceRemovedCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ device: IOHIDDevice
) {
    guard let context else { return }
    let session = Unmanaged<HIDDeviceMonitor.MonitorSession>.fromOpaque(context).takeUnretainedValue()
    session.monitor?.handleDeviceRemoved(device, in: session)
}

private func hidInputValueCallback(
    _ context: UnsafeMutableRawPointer?,
    _ result: IOReturn,
    _ sender: UnsafeMutableRawPointer?,
    _ value: IOHIDValue
) {
    guard let context else { return }
    let session = Unmanaged<HIDDeviceMonitor.MonitorSession>.fromOpaque(context).takeUnretainedValue()
    session.monitor?.handleInputValue(value, in: session)
}
