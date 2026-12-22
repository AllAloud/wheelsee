import Foundation

public enum WheelSeeConstants {
    public static let appName = "WheelSee"
    public static let bundleIdentifier = "org.allaloud.wheelsee"
    public static let version = "0.1.0"

    /// Unique 64-bit origin tag stored in CGEventField.eventSourceUserData on
    /// every zoom event emitted by WheelSee so the event tap never recursively
    /// captures its own synthetic output ("WSZM" + version 1).
    public static let originMarker: Int64 = 0x5753_5A4D_0000_0001

    /// Independently documented WebKit CoreGraphicsTestSPI.h constants.
    public static let eventTypeField: UInt32 = 55
    public static let nativeZoomEventType: Int64 = 28

    /// Sensitivity clamp range (multiplier applied to calibrated deltas).
    public static let minSensitivity: Double = 0.25
    public static let maxSensitivity: Double = 4.0
    public static let defaultSensitivity: Double = 1.0
}
