import Foundation

/// Transport category observed from IOHIDDevice properties.
/// Never stores or logs hardware serial numbers.
public enum DeviceTransport: String, Codable, Sendable, Equatable {
    case bluetooth
    case logiBolt
    case usb
    case unknown

    public static func classify(transportString: String, productName: String) -> DeviceTransport {
        let t = transportString.lowercased()
        let p = productName.lowercased()
        if t.contains("bluetooth") || t.contains("ble") {
            return .bluetooth
        }
        if p.contains("bolt") || t.contains("bolt") {
            return .logiBolt
        }
        if t.contains("usb") {
            return .usb
        }
        return .unknown
    }

    public var displayLabel: String {
        switch self {
        case .bluetooth: return "Bluetooth"
        case .logiBolt: return "Logi Bolt"
        case .usb: return "USB"
        case .unknown: return "Other"
        }
    }
}

/// Non-PII metadata snapshot for a connected pointing device discovered via
/// nonexclusive IOHIDManager observation.
public struct DeviceFingerprint: Sendable, Equatable, Hashable, Identifiable {
    public var id: UInt64 { registryEntryID }

    public let registryEntryID: UInt64
    /// Live IORegistry entry IDs that may appear as `IOHIDEventGetSenderID` for this device:
    /// always includes `registryEntryID` plus any descendant `IOHIDEventService` entries
    /// (e.g., macOS DriverKit `AppleUserHIDEventDriver` children under `AppleUserHIDDevice`).
    public let senderRegistryIDs: Set<UInt64>
    public let vendorID: Int
    public let productID: Int
    public let locationID: UInt32
    public let productName: String
    public let manufacturer: String
    public let transportRaw: String
    public let transport: DeviceTransport
    public let supportsHorizontalWheel: Bool
    public let isBuiltInOrTrackpad: Bool

    public init(
        registryEntryID: UInt64,
        senderRegistryIDs: Set<UInt64> = [],
        vendorID: Int,
        productID: Int,
        locationID: UInt32,
        productName: String,
        manufacturer: String,
        transportRaw: String,
        supportsHorizontalWheel: Bool,
        isBuiltInOrTrackpad: Bool = false
    ) {
        self.registryEntryID = registryEntryID
        var allSenders = senderRegistryIDs
        if registryEntryID != 0 {
            allSenders.insert(registryEntryID)
        }
        allSenders.remove(0)
        self.senderRegistryIDs = allSenders
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.productName = productName
        self.manufacturer = manufacturer
        self.transportRaw = transportRaw
        self.transport = DeviceTransport.classify(
            transportString: transportRaw,
            productName: productName
        )
        self.supportsHorizontalWheel = supportsHorizontalWheel
        self.isBuiltInOrTrackpad = isBuiltInOrTrackpad
    }

    public func matchesSenderID(_ senderID: UInt64) -> Bool {
        senderID != 0 && (senderID == registryEntryID || senderRegistryIDs.contains(senderID))
    }

    /// Stable non-serial key used only to display/remember user selection locally.
    /// Runtime attribution still requires live registryEntryID validation.
    public var localSelectionKey: String {
        "\(vendorID):\(productID):\(transport.rawValue):\(locationID)"
    }

    public var displayName: String {
        let base = productName.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = base.isEmpty ? "Pointing Device (\(String(format: "0x%04X", vendorID)):\(String(format: "0x%04X", productID)))" : base
        return "\(title) (\(transport.displayLabel))"
    }
}

/// Qualified attribution strategy proven during attended device calibration.
public enum AttributionMode: String, Codable, Sendable, Equatable {
    /// Positive per-event sender registry ID matches the selected live IOHIDDevice.
    case directSenderID
    /// Driver-synthesized horizontal scroll (senderID == 0) correlated 1:1 with
    /// fresh, exclusive nonexclusive raw HID horizontal ticks from the selected device.
    case boundedHIDCorrelation
    /// Logi Options+ coexistence mode: driver-synthesized continuous horizontal scroll
    /// (senderID == 0, momentumPhase == 0) correlated with decoded passive HID++ 2.0
    /// `0x2150` thumbwheel rotation notifications (verified deviceIndex, dynamically
    /// discovered featureIndex, direction sign, and gesture state boundaries).
    case hidppThumbWheelCorrelation

    public var displayName: String {
        switch self {
        case .directSenderID:
            return "Direct Hardware Sender ID"
        case .boundedHIDCorrelation:
            return "Bounded Raw HID Correlation"
        case .hidppThumbWheelCorrelation:
            return "Logi Options+ HID++ 0x2150"
        }
    }
}

/// Immutable record of an explicitly selected and calibrated physical mouse.
public struct SelectedDeviceCalibration: Codable, Sendable, Equatable {
    public let registryEntryID: UInt64
    public let senderRegistryIDs: Set<UInt64>
    public let localSelectionKey: String
    public let vendorID: Int
    public let productID: Int
    public let locationID: UInt32
    public let displayName: String
    public let transport: DeviceTransport
    public let attributionMode: AttributionMode
    /// Observed sign relation between raw HID / HID++ 0x2150 ticks and CGEvent axis2 (+1 or -1).
    public let hidToEventSign: Int
    /// Dynamically discovered HID++ 2.0 device slot index (for `hidppThumbWheelCorrelation`).
    public let hidppDeviceIndex: UInt8?
    /// Dynamically discovered HID++ 2.0 `0x2150` feature index (for `hidppThumbWheelCorrelation`).
    public let hidppFeatureIndex: UInt8?
    /// Verified live driver Unix PID observed during calibration/rebind for `hidppThumbWheelCorrelation`
    /// (used strictly as an additional provenance filter alongside genuine `0x2150` evidence;
    /// never persisted across relaunches and never sufficient on its own).
    public let verifiedDriverPID: Int32?
    /// Whether the user confirmed actual native full-screen magnification worked on this setup.
    public let nativeZoomVerified: Bool
    public let calibratedAtUptimeNs: UInt64
    /// Native zoom post destination verified during attended calibration.
    public let postDestination: ZoomPostDestination
    /// macOS operating system version string active when visual zoom was confirmed.
    /// If non-nil and the OS version changes later, automatic rebind refuses stale confirmation.
    public let osVersionString: String?

    public init(
        registryEntryID: UInt64,
        senderRegistryIDs: Set<UInt64> = [],
        localSelectionKey: String,
        vendorID: Int,
        productID: Int,
        locationID: UInt32,
        displayName: String,
        transport: DeviceTransport,
        attributionMode: AttributionMode,
        hidToEventSign: Int = 1,
        hidppDeviceIndex: UInt8? = nil,
        hidppFeatureIndex: UInt8? = nil,
        verifiedDriverPID: Int32? = nil,
        nativeZoomVerified: Bool,
        calibratedAtUptimeNs: UInt64,
        postDestination: ZoomPostDestination = .session,
        osVersionString: String? = nil
    ) {
        self.registryEntryID = registryEntryID
        var allSenders = senderRegistryIDs
        if registryEntryID != 0 {
            allSenders.insert(registryEntryID)
        }
        allSenders.remove(0)
        self.senderRegistryIDs = allSenders
        self.localSelectionKey = localSelectionKey
        self.vendorID = vendorID
        self.productID = productID
        self.locationID = locationID
        self.displayName = displayName
        self.transport = transport
        self.attributionMode = attributionMode
        self.hidToEventSign = hidToEventSign >= 0 ? 1 : -1
        self.hidppDeviceIndex = hidppDeviceIndex
        self.hidppFeatureIndex = hidppFeatureIndex
        self.verifiedDriverPID = (verifiedDriverPID ?? 0) > 0 ? verifiedDriverPID : nil
        self.nativeZoomVerified = nativeZoomVerified
        self.calibratedAtUptimeNs = calibratedAtUptimeNs
        self.postDestination = postDestination
        self.osVersionString = osVersionString
    }

    private enum CodingKeys: String, CodingKey {
        case registryEntryID
        case senderRegistryIDs
        case localSelectionKey
        case vendorID
        case productID
        case locationID
        case displayName
        case transport
        case attributionMode
        case hidToEventSign
        case hidppDeviceIndex
        case hidppFeatureIndex
        case nativeZoomVerified
        case calibratedAtUptimeNs
        case postDestination
        case osVersionString
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let regID = try c.decode(UInt64.self, forKey: .registryEntryID)
        let decodedSenders = try c.decodeIfPresent(Set<UInt64>.self, forKey: .senderRegistryIDs) ?? []
        var allSenders = decodedSenders
        if regID != 0 {
            allSenders.insert(regID)
        }
        allSenders.remove(0)
        self.registryEntryID = regID
        self.senderRegistryIDs = allSenders
        self.localSelectionKey = try c.decode(String.self, forKey: .localSelectionKey)
        self.vendorID = try c.decode(Int.self, forKey: .vendorID)
        self.productID = try c.decode(Int.self, forKey: .productID)
        self.locationID = try c.decode(UInt32.self, forKey: .locationID)
        self.displayName = try c.decode(String.self, forKey: .displayName)
        self.transport = try c.decode(DeviceTransport.self, forKey: .transport)
        self.attributionMode = try c.decode(AttributionMode.self, forKey: .attributionMode)
        let rawSign = try c.decodeIfPresent(Int.self, forKey: .hidToEventSign) ?? 1
        self.hidToEventSign = rawSign >= 0 ? 1 : -1
        self.hidppDeviceIndex = try c.decodeIfPresent(UInt8.self, forKey: .hidppDeviceIndex)
        self.hidppFeatureIndex = try c.decodeIfPresent(UInt8.self, forKey: .hidppFeatureIndex)
        self.verifiedDriverPID = nil
        self.nativeZoomVerified = try c.decode(Bool.self, forKey: .nativeZoomVerified)
        self.calibratedAtUptimeNs = try c.decode(UInt64.self, forKey: .calibratedAtUptimeNs)
        self.postDestination = try c.decodeIfPresent(ZoomPostDestination.self, forKey: .postDestination) ?? .session
        self.osVersionString = try c.decodeIfPresent(String.self, forKey: .osVersionString)
    }

    /// Durable calibration facts only. Registry IDs, uptime and driver PID belong
    /// to a particular login/device generation and must never authorize a relaunch.
    public func persistedProfile() -> SelectedDeviceCalibration {
        SelectedDeviceCalibration(
            registryEntryID: 0,
            localSelectionKey: localSelectionKey,
            vendorID: vendorID,
            productID: productID,
            locationID: locationID,
            displayName: displayName,
            transport: transport,
            attributionMode: attributionMode,
            hidToEventSign: hidToEventSign,
            hidppDeviceIndex: hidppDeviceIndex,
            hidppFeatureIndex: hidppFeatureIndex,
            nativeZoomVerified: nativeZoomVerified,
            calibratedAtUptimeNs: 0,
            postDestination: postDestination,
            osVersionString: osVersionString
        )
    }

    /// Fresh runtime attribution is still mandatory; the stable profile only
    /// remembers the attended result and the matching direction.
    public var supportsAutomaticRebind: Bool {
        guard nativeZoomVerified else { return false }
        switch attributionMode {
        case .directSenderID, .boundedHIDCorrelation: return true
        case .hidppThumbWheelCorrelation:
            return hidppDeviceIndex != nil && hidppFeatureIndex != nil
        }
    }

    public func matchesSenderID(_ senderID: UInt64) -> Bool {
        senderID != 0 && (senderID == registryEntryID || senderRegistryIDs.contains(senderID))
    }
}
