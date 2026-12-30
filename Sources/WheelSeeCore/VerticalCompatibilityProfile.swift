import Foundation

/// An independent attended vertical-only capability. No native zoom pulse,
/// horizontal slot, live registry ID, PID or input trace is persisted.
public struct VerticalCompatibilityProfile: Codable, Equatable, Sendable {
    public let localSelectionKey: String
    public let vendorID: Int
    public let productID: Int
    public let locationID: UInt32
    public let displayName: String
    public let transport: DeviceTransport
    public let osVersionString: String

    init(device: DeviceFingerprint, osVersionString: String) {
        localSelectionKey = device.localSelectionKey
        vendorID = device.vendorID
        productID = device.productID
        locationID = device.locationID
        displayName = device.displayName
        transport = device.transport
        self.osVersionString = osVersionString
    }

    public static func isEligible(_ device: DeviceFingerprint) -> Bool {
        device.vendorID == 0x046D && device.transport == .bluetooth
            && !device.isBuiltInOrTrackpad && !device.senderRegistryIDs.isEmpty
    }

    public func matches(_ device: DeviceFingerprint) -> Bool {
        Self.isEligible(device) && vendorID == device.vendorID && productID == device.productID
            && localSelectionKey == device.localSelectionKey && locationID == device.locationID
            && transport == device.transport
    }
}

/// Explicit listen-only observation of a selected individual Bluetooth mouse.
/// Shared receiver input has no reliable per-slot vertical provenance and is
/// not eligible. Require two independent raw/event matches in each direction.
public struct VerticalSetupAccumulator: Equatable, Sendable {
    public let device: DeviceFingerprint
    public let verifiedPID: Int32
    public private(set) var positive = 0
    public private(set) var negative = 0
    private var lastMatchedRawNs: UInt64 = 0
    private var signRelation: Bool?

    public init(device: DeviceFingerprint, verifiedPID: Int32) {
        self.device = device
        self.verifiedPID = verifiedPID
    }

    public var isReady: Bool { positive >= 2 && negative >= 2 }

    public mutating func observe(_ event: ScrollEventSnapshot, raw: [RawHIDWheelSample]) {
        guard VerticalCompatibilityProfile.isEligible(device), verifiedPID > 0,
              event.sourceProcessID == verifiedPID,
              event.senderID == 0 || device.senderRegistryIDs.contains(event.senderID),
              event.hasNonZeroVerticalAxis, !event.hasNonZeroHorizontalAxis,
              !event.hasNonZeroTertiaryAxis, !event.modifiers.hasBlockingModifier,
              event.fixedPtAxis1.isFinite, event.fixedPtAxis2.isFinite, event.fixedPtAxis3.isFinite,
              event.momentumPhase == 0, event.scrollPhase == 0 || event.scrollPhase == 1,
              event.userData != WheelSeeEventConstants.originMarker,
              event.eventTypeField55 != WheelSeeEventConstants.nativeZoomEventType,
              event.eventTypeField55 != WheelSeeEventConstants.gestureEventType else { return }
        let now = event.timestampNs
        guard !raw.contains(where: { item in
            item.registryEntryID != device.registryEntryID && item.rawDelta != 0
                && (now >= item.timestampNs ? now - item.timestampNs : item.timestampNs - now) <= 50_000_000
        }),
        let matched = raw.filter({ item in
            item.registryEntryID == device.registryEntryID && item.axis == .vertical && item.rawDelta != 0
                && item.timestampNs > lastMatchedRawNs && now >= item.timestampNs
                && now - item.timestampNs <= 25_000_000
        }).max(by: { $0.timestampNs < $1.timestampNs }) else { return }
        lastMatchedRawNs = matched.timestampNs
        let value = event.fixedPtAxis1 != 0 ? event.fixedPtAxis1
            : (event.pointAxis1 != 0 ? Double(event.pointAxis1) : Double(event.lineAxis1))
        let sameSign = (value > 0) == (matched.rawDelta > 0)
        if let signRelation, sameSign != signRelation {
            positive = 0
            negative = 0
            self.signRelation = nil
            return
        }
        signRelation = sameSign
        if matched.rawDelta > 0 { positive = min(2, positive + 1) }
        else { negative = min(2, negative + 1) }
    }

    public func profile(osVersionString: String) -> VerticalCompatibilityProfile? {
        guard isReady, !osVersionString.isEmpty, VerticalCompatibilityProfile.isEligible(device) else { return nil }
        return VerticalCompatibilityProfile(device: device, osVersionString: osVersionString)
    }
}
