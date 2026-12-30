// Adapted in part from MXSwipe (https://github.com/mstallone/mxswipe,
// commit d244902979230e2eb5bd5c99169393fdf01ac0d7, Copyright (c) 2026 Matt Stallone, MIT License)
// and Logitech HID++ 2.0 documentation (Logitech/cpg-docs hidpp20/README.rst,
// commit f9107a4e3190d798f9be8c5d596f255f5e5741d2).
// Strictly read-only packet framing, feature-index discovery, and 0x2150 thumbwheel decoding;
// all mouse configuration, diversion, haptic, and scroll-injection logic is intentionally omitted.

import Foundation

/// Minimal read-only Logitech HID++ 2.0 packet representation.
/// Supports short (0x10, 7-byte) and long (0x11, 20-byte) reports with or without
/// a leading report ID byte depending on macOS transport delivery.
public struct HIDPPPacket: Equatable, Sendable {
    public static let shortReportID: UInt8 = 0x10
    public static let longReportID: UInt8 = 0x11
    public static let shortReportLength = 7
    public static let longReportLength = 20

    /// Dedicated rotating software IDs for WheelSee's read-only IRoot.getFeature(0x2150)
    /// discovery queries so replies to other HID++ clients (e.g., Logi Options+) and
    /// device-pushed notifications (softwareID == 0) are never confused.
    public static let softwareIDRange: ClosedRange<UInt8> = 0x0B ... 0x0E

    /// HID++ 2.0 feature IDs relevant to passive thumbwheel observation.
    public static let rootFeatureIndex: UInt8 = 0x00
    public static let thumbWheelFeatureID: UInt16 = 0x2150

    /// Logitech Vendor ID and Logi Bolt USB Receiver Product ID.
    public static let logitechVendorID: Int = 0x046D
    public static let boltReceiverProductID: Int = 0xC548

    public let reportID: UInt8?
    public let deviceIndex: UInt8
    public let featureIndex: UInt8
    public let function: UInt8
    public let softwareID: UInt8
    public let parameters: [UInt8]

    public init(
        reportID: UInt8?,
        deviceIndex: UInt8,
        featureIndex: UInt8,
        function: UInt8,
        softwareID: UInt8,
        parameters: [UInt8]
    ) {
        self.reportID = reportID
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.function = function
        self.softwareID = softwareID
        self.parameters = parameters
    }

    /// True for HID++ 2.0 error (featureIndex 0xFF) or HID++ 1.0 receiver error (0x8F on short report).
    public var isError: Bool {
        featureIndex == 0xFF || (reportID == Self.shortReportID && featureIndex == 0x8F)
    }

    public var errorCode: UInt8? {
        isError && parameters.count > 1 ? parameters[1] : nil
    }

    /// Receiver HID++ 1.0 notification indicating a paired wireless device's link changed.
    public var isDeviceConnectionNotification: Bool {
        featureIndex == 0x41
    }

    /// Bit 6 of parameter 0 is clear while the wireless link is established.
    public var reportsEstablishedLink: Bool {
        isDeviceConnectionNotification && parameters.first.map { ($0 & 0x40) == 0 } == true
    }

    public static func parse(_ data: Data, reportID providedReportID: UInt32? = nil) -> HIDPPPacket? {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return nil
            }
            return parse(UnsafeBufferPointer(start: base, count: raw.count), reportID: providedReportID)
        }
    }

    /// Strictly validates HID++ 2.0 transport framing (report ID `0x10` short or `0x11` long)
    /// and minimum report length (7 bytes for short, 20 bytes for long — or 6/19 when macOS
    /// strips the leading report ID and delivers it via `providedReportID`).
    /// Rejects truncated, malformed, and non-HID++ reports.
    public static func parse(
        _ bytes: UnsafeBufferPointer<UInt8>,
        reportID providedReportID: UInt32? = nil
    ) -> HIDPPPacket? {
        guard let first = bytes.first else { return nil }

        let resolvedReportID: UInt8
        let offset: Int
        let minPayloadLength: Int

        if first == shortReportID || first == longReportID {
            // If IOKit also supplied a non-zero reportID, it MUST agree with byte 0.
            if let provided = providedReportID, provided != 0, provided != UInt32(first) {
                return nil
            }
            resolvedReportID = first
            offset = 1
            minPayloadLength = (first == shortReportID) ? shortReportLength : longReportLength
        } else if let provided = providedReportID,
                  provided == UInt32(shortReportID) || provided == UInt32(longReportID) {
            resolvedReportID = UInt8(provided)
            offset = 0
            minPayloadLength = (resolvedReportID == shortReportID) ? (shortReportLength - 1) : (longReportLength - 1)
        } else {
            // Neither byte 0 nor IOKit reportID is a valid HID++ 0x10/0x11 report ID.
            return nil
        }

        guard bytes.count >= minPayloadLength, bytes.count >= offset + 3 else {
            return nil
        }

        return HIDPPPacket(
            reportID: resolvedReportID,
            deviceIndex: bytes[offset],
            featureIndex: bytes[offset + 1],
            function: bytes[offset + 2] >> 4,
            softwareID: bytes[offset + 2] & 0x0F,
            parameters: Array(bytes[(offset + 3)...])
        )
    }

    /// Builds a strictly read-only HID++ 2.0 `IRoot.getFeature(featureID)` long request
    /// (`featureIndex = 0x00, function = 0`). Never writes mouse configuration or diversion state.
    public static func readOnlyGetFeatureRequest(
        deviceIndex: UInt8,
        featureID: UInt16 = thumbWheelFeatureID,
        softwareID: UInt8 = softwareIDRange.lowerBound
    ) -> Data {
        var bytes = [UInt8](repeating: 0, count: longReportLength)
        bytes[0] = longReportID
        bytes[1] = deviceIndex
        bytes[2] = rootFeatureIndex
        bytes[3] = softwareID & 0x0F // function 0 << 4 | softwareID
        bytes[4] = UInt8((featureID >> 8) & 0xFF)
        bytes[5] = UInt8(featureID & 0xFF)
        bytes[6] = 0x00
        return Data(bytes)
    }

    /// Returns `true` if this packet answers an in-flight `IRoot.getFeature` request
    /// for `(deviceIndex, softwareID)` (either success or HID++ 1.0/2.0 error).
    public func answersReadOnlyGetFeature(deviceIndex expectedDevice: UInt8, softwareID expectedSW: UInt8) -> Bool {
        guard deviceIndex == expectedDevice else { return false }
        if isError {
            return parameters.first.map { ($0 & 0x0F) == (expectedSW & 0x0F) } == true
        }
        return featureIndex == Self.rootFeatureIndex
            && function == 0
            && softwareID == (expectedSW & 0x0F)
    }

    /// Extracts the non-zero feature index returned by a successful `IRoot.getFeature` reply.
    public var discoveredFeatureIndex: UInt8? {
        guard !isError, featureIndex == Self.rootFeatureIndex, let idx = parameters.first, idx != 0 else {
            return nil
        }
        return idx
    }
}

/// Gesture lifecycle state reported in byte 4 of a HID++ 2.0 `0x2150` thumbwheel notification.
public enum HIDPPThumbWheelGestureState: UInt8, Codable, Sendable, Equatable {
    case inactive = 0
    case began = 1
    case changed = 2
    case ended = 3

    public var isActiveGesture: Bool {
        self == .began || self == .changed
    }
}

/// Decoded HID++ 2.0 `0x2150` thumbwheel rotation/touch notification.
/// Strictly matches device-pushed notifications (`softwareID == 0, function == 0`) for
/// the discovered `(deviceIndex, featureIndex)` pair; ignores all unrelated vendor traffic.
public struct HIDPPThumbWheelReport: Equatable, Sendable {
    public let deviceIndex: UInt8
    public let featureIndex: UInt8
    public let delta: Int16
    public let state: HIDPPThumbWheelGestureState

    public init(
        deviceIndex: UInt8,
        featureIndex: UInt8,
        delta: Int16,
        state: HIDPPThumbWheelGestureState
    ) {
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.delta = delta
        self.state = state
    }

    public init?(packet: HIDPPPacket, expectedDeviceIndex: UInt8, expectedFeatureIndex: UInt8) {
        guard packet.deviceIndex == expectedDeviceIndex,
              packet.featureIndex == expectedFeatureIndex,
              packet.softwareID == 0,
              packet.function == 0,
              packet.parameters.count >= 6,
              let state = HIDPPThumbWheelGestureState(rawValue: packet.parameters[4]) else {
            return nil
        }
        let unsigned = (UInt16(packet.parameters[0]) << 8) | UInt16(packet.parameters[1])
        self.deviceIndex = packet.deviceIndex
        self.featureIndex = packet.featureIndex
        self.delta = Int16(bitPattern: unsigned)
        self.state = state
    }
}

/// Timestamped, decoded HID++ 2.0 `0x2150` thumbwheel notification bound to a live IORegistry device.
/// Contains only decoded rotation/state metadata — never raw report payloads or serial numbers.
public struct HIDPPThumbWheelSample: Sendable, Equatable {
    public let timestampNs: UInt64
    public let registryEntryID: UInt64
    public let deviceIndex: UInt8
    public let featureIndex: UInt8
    public let delta: Int16
    public let state: HIDPPThumbWheelGestureState

    public init(
        timestampNs: UInt64,
        registryEntryID: UInt64,
        deviceIndex: UInt8,
        featureIndex: UInt8,
        delta: Int16,
        state: HIDPPThumbWheelGestureState
    ) {
        self.timestampNs = timestampNs
        self.registryEntryID = registryEntryID
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.delta = delta
        self.state = state
    }
}

/// Pure, bounded, allocation-free tracker of active HID++ 2.0 `0x2150` thumbwheel gestures
/// for correlating Options+-interpolated continuous horizontal scroll frames.
public struct HIDPPThumbWheelGestureTracker: Sendable, Equatable {
    public struct DeviceGestureState: Sendable, Equatable {
        public let registryEntryID: UInt64
        public let deviceIndex: UInt8
        public let featureIndex: UInt8
        public var lastReportTimestampNs: UInt64
        public var gestureBeganTimestampNs: UInt64?
        public var admittedScrollBegin: Bool
        public var lastRotationTimestampNs: UInt64
        public var lastNonZeroDelta: Int16
        public var state: HIDPPThumbWheelGestureState
        public var endedTimestampNs: UInt64?
        /// Bounded per-report interpolated frame budget so unrelated floods of continuous
        /// synthetic scrolls cannot ride an active gesture window indefinitely.
        public var remainingFramesBudget: Int
        /// Bounded post-end drain frame budget (closed immediately on CGEvent scrollPhase == 4).
        public var remainingPostEndDrainFrames: Int
    }

    public enum CorrelationCheck: Sendable, Equatable {
        case matched
        case noActiveGesture
        case signMismatch
        case budgetExhausted
    }

    public static let defaultMaxFramesPerReport: Int = 4
    public static let defaultMaxPostEndDrainFrames: Int = 2

    private var states: [DeviceGestureState] = []
    public let maxTrackedDevices: Int
    public let maxFramesPerReport: Int
    public let maxPostEndDrainFrames: Int

    public init(
        maxTrackedDevices: Int = 8,
        maxFramesPerReport: Int = HIDPPThumbWheelGestureTracker.defaultMaxFramesPerReport,
        maxPostEndDrainFrames: Int = HIDPPThumbWheelGestureTracker.defaultMaxPostEndDrainFrames
    ) {
        self.maxTrackedDevices = max(1, maxTrackedDevices)
        self.maxFramesPerReport = max(1, maxFramesPerReport)
        self.maxPostEndDrainFrames = max(0, maxPostEndDrainFrames)
    }

    public mutating func clear() {
        states.removeAll(keepingCapacity: true)
    }

    public mutating func invalidateSlot(registryEntryID: UInt64, deviceIndex: UInt8) {
        states.removeAll { $0.registryEntryID == registryEntryID && $0.deviceIndex == deviceIndex }
    }

    public mutating func record(_ sample: HIDPPThumbWheelSample) {
        if let idx = states.firstIndex(where: {
            $0.registryEntryID == sample.registryEntryID
                && $0.deviceIndex == sample.deviceIndex
                && $0.featureIndex == sample.featureIndex
        }) {
            var current = states[idx]
            // Delayed/duplicate reports cannot reopen or refill an earlier gesture.
            guard sample.timestampNs > current.lastReportTimestampNs else { return }
            current.lastReportTimestampNs = sample.timestampNs
            if sample.state == .began || (sample.state == .changed && !current.state.isActiveGesture) {
                current.gestureBeganTimestampNs = sample.state == .began ? sample.timestampNs : nil
                current.admittedScrollBegin = false
                current.lastRotationTimestampNs = 0
                current.lastNonZeroDelta = 0
                current.remainingFramesBudget = 0
                current.remainingPostEndDrainFrames = 0
                current.endedTimestampNs = nil
            }
            current.state = sample.state
            if sample.delta != 0 {
                current.lastRotationTimestampNs = sample.timestampNs
                current.lastNonZeroDelta = sample.delta
                current.remainingFramesBudget = maxFramesPerReport
                if sample.state.isActiveGesture {
                    current.endedTimestampNs = nil
                    current.remainingPostEndDrainFrames = maxPostEndDrainFrames
                }
            }
            if sample.state == .ended || sample.state == .inactive {
                if current.endedTimestampNs == nil {
                    current.endedTimestampNs = sample.timestampNs
                    current.remainingPostEndDrainFrames = maxPostEndDrainFrames
                }
            } else if sample.state == .began {
                current.endedTimestampNs = nil
                current.remainingPostEndDrainFrames = maxPostEndDrainFrames
            }
            states[idx] = current
            return
        }

        if states.count >= maxTrackedDevices {
            states.removeFirst()
        }
        states.append(DeviceGestureState(
            registryEntryID: sample.registryEntryID,
            deviceIndex: sample.deviceIndex,
            featureIndex: sample.featureIndex,
            lastReportTimestampNs: sample.timestampNs,
            gestureBeganTimestampNs: sample.state == .began ? sample.timestampNs : nil,
            admittedScrollBegin: false,
            lastRotationTimestampNs: sample.delta != 0 ? sample.timestampNs : 0,
            lastNonZeroDelta: sample.delta,
            state: sample.state,
            endedTimestampNs: (sample.state == .ended || sample.state == .inactive) ? sample.timestampNs : nil,
            remainingFramesBudget: sample.delta != 0 ? maxFramesPerReport : 0,
            remainingPostEndDrainFrames: maxPostEndDrainFrames
        ))
    }

    /// Evaluates AND consumes one bounded frame from an active (or briefly draining) decoded
    /// `0x2150` thumbwheel gesture on `(registryEntryID, deviceIndex, featureIndex)` with
    /// matching sign. Closes the drain window immediately once a `scrollPhase == 4` end frame
    /// is consumed.
    public mutating func consumeIfMatched(
        registryEntryID: UInt64,
        deviceIndex: UInt8,
        featureIndex: UInt8,
        eventTimestampNs: UInt64,
        eventDelta: Double,
        isGestureEndPhase: Bool,
        isGestureBeginPhase: Bool = false,
        hidToEventSign: Int,
        activeReportWindowNs: UInt64,
        postEndDrainWindowNs: UInt64
    ) -> CorrelationCheck {
        guard let idx = states.firstIndex(where: {
            $0.registryEntryID == registryEntryID
                && $0.deviceIndex == deviceIndex
                && $0.featureIndex == featureIndex
        }) else {
            return .noActiveGesture
        }
        var current = states[idx]
        guard current.lastNonZeroDelta != 0, current.lastRotationTimestampNs != 0 else {
            return .noActiveGesture
        }
        guard eventTimestampNs >= current.lastRotationTimestampNs else {
            return .noActiveGesture
        }

        let expectedPositive = (current.lastNonZeroDelta > 0) == (hidToEventSign > 0)
        let actualPositive = eventDelta > 0
        if expectedPositive != actualPositive {
            return .signMismatch
        }

        if current.state.isActiveGesture {
            guard (eventTimestampNs - current.lastRotationTimestampNs) <= activeReportWindowNs else {
                return .noActiveGesture
            }
            guard current.remainingFramesBudget > 0 else {
                return .budgetExhausted
            }
            current.remainingFramesBudget -= 1
            if isGestureBeginPhase { current.admittedScrollBegin = true }
            if isGestureEndPhase {
                current.remainingFramesBudget = 0
                current.remainingPostEndDrainFrames = 0
                current.admittedScrollBegin = false
            }
            states[idx] = current
            return .matched
        } else {
            guard let endedNs = current.endedTimestampNs,
                  eventTimestampNs >= endedNs,
                  (eventTimestampNs - endedNs) <= postEndDrainWindowNs,
                  (eventTimestampNs - current.lastRotationTimestampNs) <= (activeReportWindowNs + postEndDrainWindowNs) else {
                return .noActiveGesture
            }
            guard current.remainingPostEndDrainFrames > 0 else {
                return .budgetExhausted
            }
            current.remainingPostEndDrainFrames = isGestureEndPhase ? 0 : (current.remainingPostEndDrainFrames - 1)
            states[idx] = current
            return .matched
        }
    }

    /// A new, explicitly begun thumbwheel gesture may follow earlier vertical
    /// wheel activity. This is not permission to consume momentum or mixed axes.
    /// Require a fresh nonzero report after the latest vertical observation and
    /// an actual synthetic begin envelope (or a previously matched begin).
    public func canFollowEarlierVerticalActivity(
        registryEntryID: UInt64, deviceIndex: UInt8, featureIndex: UInt8,
        latestVerticalNs: UInt64, eventTimestampNs: UInt64, scrollPhase: Int64,
        maxFreshAgeNs: UInt64
    ) -> Bool {
        guard let current = states.first(where: {
            $0.registryEntryID == registryEntryID && $0.deviceIndex == deviceIndex
                && $0.featureIndex == featureIndex
        }), current.state.isActiveGesture,
              let began = current.gestureBeganTimestampNs,
              began > latestVerticalNs,
              current.lastRotationTimestampNs >= began,
              current.lastNonZeroDelta != 0,
              eventTimestampNs >= current.lastRotationTimestampNs,
              eventTimestampNs - current.lastRotationTimestampNs <= maxFreshAgeNs,
              (scrollPhase == 1 || (scrollPhase == 2 && current.admittedScrollBegin)) else {
            return false
        }
        return true
    }

    /// Returns whether any OTHER tracked `(registryEntryID, deviceIndex)` had `0x2150` activity
    /// within `silenceWindowNs` of `eventTimestampNs`.
    public func hasConcurrentOtherDeviceActivity(
        excludingRegistryID: UInt64,
        excludingDeviceIndex: UInt8?,
        at eventTimestampNs: UInt64,
        silenceWindowNs: UInt64
    ) -> Bool {
        for entry in states {
            if entry.registryEntryID == excludingRegistryID && (excludingDeviceIndex == nil || entry.deviceIndex == excludingDeviceIndex) {
                continue
            }
            guard entry.lastRotationTimestampNs != 0 else { continue }
            let delta = eventTimestampNs >= entry.lastRotationTimestampNs
                ? (eventTimestampNs - entry.lastRotationTimestampNs)
                : (entry.lastRotationTimestampNs - eventTimestampNs)
            if delta <= silenceWindowNs {
                return true
            }
        }
        return false
    }
}
