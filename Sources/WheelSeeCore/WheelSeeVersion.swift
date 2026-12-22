/// Semantic version and immutable protocol constants for WheelSee.
public enum WheelSeeConstants {
    public static let bundleIdentifier = "org.allaloud.wheelsee"
    public static let marketingVersion = "0.1.0"
    public static let buildVersion = "1"

    /// Independently documented WebKit CoreGraphicsTestSPI.h constants
    /// (Apple Inc., BSD-2-Clause-style, commit 2b067ff578ade4f1c1278693ab92fa5e28ac9dd4).
    public static let eventTypeFieldRawValue: UInt32 = 55
    public static let nativeZoomEventTypeRawValue: Int64 = 28
    public static let gestureEventTypeRawValue: Int64 = 29

    /// Unique user-data marker stamped on WheelSee-generated events to prevent recursion.
    public static let originMarkerMagic: Int64 = 0x5753_5A4D_0000_0001
}
