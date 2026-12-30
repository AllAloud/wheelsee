import Foundation

/// A nil PID is insufficient: multiple matching processes are ambiguous,
/// not evidence the Logitech driver is absent.
public enum VerifiedDriverContext: Equatable, Sendable {
    case unknown, absent, uniquelyVerified(Int32), openLogiCandidate, ambiguous

    public init(verifiedPIDs: Set<Int32>) {
        let positive = verifiedPIDs.filter { $0 > 0 }
        if positive.isEmpty { self = .absent }
        else if positive.count == 1, let pid = positive.first { self = .uniquelyVerified(pid) }
        else { self = .ambiguous }
    }
}

/// Only attended verified modes for the same user-selected device. No
/// broad device guessing, automatic calibration, or new driver attribution.
public enum VerifiedProfileResolver {
    public static func matchesIdentity(_ a: SelectedDeviceCalibration, _ b: SelectedDeviceCalibration) -> Bool {
        a.vendorID == b.vendorID && a.productID == b.productID && a.transport == b.transport
            && a.localSelectionKey == b.localSelectionKey
            && a.locationID == b.locationID && a.postDestination == b.postDestination
            && a.osVersionString == b.osVersionString
    }

    public static func admittedProfiles(primary: SelectedDeviceCalibration?, profiles: [SelectedDeviceCalibration]) -> [SelectedDeviceCalibration] {
        guard let primary, primary.supportsAutomaticRebind else { return [] }
        var admitted = [primary.persistedProfile()]
        let eligible = profiles.filter { $0.supportsAutomaticRebind && matchesIdentity(primary, $0)
            && $0.attributionMode != primary.attributionMode }
        for mode in [AttributionMode.directSenderID, .boundedHIDCorrelation, .hidppThumbWheelCorrelation] {
            let matching = eligible.filter { $0.attributionMode == mode }.map { $0.persistedProfile() }
            // An exact repeated fact is harmless; divergent alternate facts
            // must be requalified rather than guessed.
            if let first = matching.first, matching.allSatisfy({ $0 == first }) {
                admitted.append(first)
            }
        }
        return admitted
    }

    public static func choose(primary: SelectedDeviceCalibration, profiles: [SelectedDeviceCalibration],
                              driver: VerifiedDriverContext) -> SelectedDeviceCalibration? {
        let admitted = admittedProfiles(primary: primary, profiles: profiles)
        let options = admitted.first { $0.attributionMode == .hidppThumbWheelCorrelation }
        // Direct and bounded generic devices remain independent of unrelated
        // installed drivers. A previously qualified paired Options+ profile
        // is the only reason to switch automatically.
        guard let options else { return admitted.first }
        switch driver {
        case .unknown: return primary.persistedProfile()
        case .uniquelyVerified(let pid): return pid > 0 ? options : nil
        case .absent, .openLogiCandidate: return admitted.first { $0.attributionMode == .directSenderID }
        case .ambiguous: return nil
        }
    }
}
