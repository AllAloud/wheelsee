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
    /// Driver-synthesized horizontal scroll (senderID == 0, momentumPhase == 0) correlated
    /// within a bounded window with nonexclusive raw input report activity on the selected
    /// device's sibling vendor HID interface (e.g., Logi Options+ diverting thumbwheel).
    case boundedVendorReportCorrelation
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
    /// Observed sign relation between raw HID horizontal ticks and CGEvent axis2 (+1 or -1).
    public let hidToEventSign: Int
    /// Whether the user confirmed actual native full-screen magnification worked on this setup.
    public let nativeZoomVerified: Bool
    public let calibratedAtUptimeNs: UInt64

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
        nativeZoomVerified: Bool,
        calibratedAtUptimeNs: UInt64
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
        self.nativeZoomVerified = nativeZoomVerified
        self.calibratedAtUptimeNs = calibratedAtUptimeNs
    }

    public func matchesSenderID(_ senderID: UInt64) -> Bool {
        senderID != 0 && (senderID == registryEntryID || senderRegistryIDs.contains(senderID))
    }
}
