import CoreGraphics
import WheelSeeCore

/// Public CGEvent fields only, evaluated synchronously on a listen-only tap.
/// This observer does not take a normal classifier snapshot or inspect sender,
/// backing object, recipient, actual delta values beyond presence, or location.
enum AnnotatedScrollProbe {
    static func observe(_ event: CGEvent, verifiedDriverPID: Int32?,
                        evidence: inout AnnotatedScrollEvidence) {
        let x = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let y = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let z = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis3)
        let axis: AnnotatedScrollEvidence.Axis
        if !x.isFinite || !y.isFinite || !z.isFinite {
            axis = .invalid
        } else {
            let horizontal = abs(x) > 1e-9 ||
                event.getIntegerValueField(.scrollWheelEventDeltaAxis2) != 0 ||
                event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) != 0
            let vertical = abs(y) > 1e-9 ||
                event.getIntegerValueField(.scrollWheelEventDeltaAxis1) != 0 ||
                event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) != 0
            let tertiary = abs(z) > 1e-9 ||
                event.getIntegerValueField(.scrollWheelEventDeltaAxis3) != 0 ||
                event.getIntegerValueField(.scrollWheelEventPointDeltaAxis3) != 0
            if horizontal { axis = vertical || tertiary ? .mixed : .horizontal }
            else if vertical && !tertiary { axis = .vertical }
            else { axis = .otherOrZero }
        }

        let scrollPhase = event.getIntegerValueField(.scrollWheelEventScrollPhase)
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase)
        let phase: AnnotatedScrollEvidence.Phase = momentum != 0 ? .momentum
            : (scrollPhase == 0 || scrollPhase == 1 ? .fresh : .continuation)
        let source = event.getIntegerValueField(.eventSourceUnixProcessID)
        let driver = verifiedDriverPID.map { $0 > 0 && Int64($0) == source } ?? false
        evidence.observe(axis: axis, phase: phase, verifiedDriver: driver)
    }
}
