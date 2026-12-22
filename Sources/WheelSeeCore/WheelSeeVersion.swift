/// Semantic version and bundle identity constants for WheelSee.
public enum WheelSeeConstants {
    public static let bundleIdentifier = "org.allaloud.wheelsee"
    public static let marketingVersion = "0.1.0"
    public static let buildVersion = "1"

    /// Forwarded aliases matching `WheelSeeEventConstants` and `CWheelSeeSPI.h`.
    public static let eventTypeFieldRawValue: UInt32 = WheelSeeEventConstants.eventTypeField55
    public static let nativeZoomEventTypeRawValue: Int64 = WheelSeeEventConstants.nativeZoomEventType
    public static let gestureEventTypeRawValue: Int64 = WheelSeeEventConstants.gestureEventType
    public static let originMarkerMagic: Int64 = WheelSeeEventConstants.originMarker
}
