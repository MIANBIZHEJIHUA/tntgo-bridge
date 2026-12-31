// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// A press or release of the TNT Go keyboard's dedicated voice key.
public struct VoiceKeyEvent: Equatable, Sendable {
    public enum Edge: Equatable, Sendable {
        case down
        case up
    }

    public let edge: Edge
    public let timestamp: TimeInterval

    public init(edge: Edge, timestamp: TimeInterval) {
        self.edge = edge
        self.timestamp = timestamp
    }
}

/// The 8-byte payload of HID report 1, a standard boot-keyboard report.
///
/// TNT Go reports its dedicated voice key as Keyboard/Keypad usage `0xAC` in
/// one of the six key slots. `0xAC` has no macOS virtual key-code mapping, so
/// macOS receives the key press but does not turn it into a key event.
public struct BootKeyboardReport: Equatable, Sendable {
    public static let reportID: UInt8 = 1
    public static let payloadLength = 8
    public static let voiceUsage: UInt8 = 0xAC

    public let modifiers: UInt8
    public let keyUsages: [UInt8]

    public init(modifiers: UInt8, keyUsages: [UInt8]) {
        self.modifiers = modifiers
        self.keyUsages = keyUsages.filter { $0 != 0 }
    }

    public init?(payload: [UInt8]) {
        guard payload.count >= Self.payloadLength else { return nil }
        modifiers = payload[0]
        keyUsages = payload[2..<8].filter { $0 != 0 }
    }

    public var usesVoiceKey: Bool {
        keyUsages.contains(Self.voiceUsage)
    }
}

/// The 2-byte payload of HID report 9 (Consumer Control usage array).
///
/// The voice key is normally in the keyboard report, but the firmware also
/// exposes a consumer "voice command" usage (`0x00AC`). Accepting both keeps
/// the detector working across firmware revisions without double-firing.
public struct ConsumerControlReport: Equatable, Sendable {
    public static let reportID: UInt8 = 9
    public static let payloadLength = 2
    public static let voiceUsage: UInt16 = 0x00AC

    public let usage: UInt16

    public init(usage: UInt16) {
        self.usage = usage
    }

    public init?(payload: [UInt8]) {
        guard payload.count >= Self.payloadLength else { return nil }
        usage = UInt16(payload[0]) | (UInt16(payload[1]) << 8)
    }

    public var usesVoiceKey: Bool {
        usage == Self.voiceUsage
    }
}

/// Helpers for the two shapes an IOKit input-report buffer can take.
///
/// Some macOS releases hand the callback the report ID as the first byte,
/// while others pass only the report payload and provide the ID separately.
public enum HIDReportPayload {
    public static func normalized(
        reportID: UInt8,
        callbackBytes: [UInt8],
        expectedPayloadLength: Int
    ) -> [UInt8]? {
        guard reportID != 0 else { return nil }
        if callbackBytes.count == expectedPayloadLength {
            return callbackBytes
        }
        if callbackBytes.count == expectedPayloadLength + 1, callbackBytes.first == reportID {
            return Array(callbackBytes.dropFirst())
        }
        // A few drivers hand over a full-sized buffer with trailing padding.
        if callbackBytes.count > expectedPayloadLength + 1, callbackBytes.first == reportID {
            return Array(callbackBytes[1...expectedPayloadLength])
        }
        return nil
    }

    /// Recovers a report ID if a callback ever supplies the ID inside the
    /// buffer but passes zero as the separate `reportID` argument.
    public static func inferredReportID(callbackID: UInt8, bytes: [UInt8]) -> UInt8 {
        guard callbackID == 0, let first = bytes.first else { return callbackID }
        switch first {
        case BootKeyboardReport.reportID where bytes.count == BootKeyboardReport.payloadLength + 1:
            return first
        case 2 where bytes.count == 8:
            return first
        case ConsumerControlReport.reportID where bytes.count == ConsumerControlReport.payloadLength + 1:
            return first
        case 10 where bytes.count == 5:
            return first
        default:
            return callbackID
        }
    }
}

/// Edge detector shared by the boot-keyboard and consumer-control paths.
public struct VoiceKeyDetector: Equatable, Sendable {
    public private(set) var isDown: Bool

    public init(isDown: Bool = false) {
        self.isDown = isDown
    }

    public mutating func process(
        bootReport: BootKeyboardReport,
        at timestamp: TimeInterval
    ) -> VoiceKeyEvent? {
        update(isPressed: bootReport.usesVoiceKey, at: timestamp)
    }

    public mutating func process(
        consumerReport: ConsumerControlReport,
        at timestamp: TimeInterval
    ) -> VoiceKeyEvent? {
        // Only the voice usage affects this detector; other media usages leave
        // the held state alone.
        guard consumerReport.usesVoiceKey else { return nil }
        return update(isPressed: true, at: timestamp)
    }

    /// Emits a release for a key that was down when the device disappeared.
    public mutating func reset(at timestamp: TimeInterval) -> VoiceKeyEvent? {
        guard isDown else { return nil }
        isDown = false
        return VoiceKeyEvent(edge: .up, timestamp: timestamp)
    }

    private mutating func update(isPressed: Bool, at timestamp: TimeInterval) -> VoiceKeyEvent? {
        guard isPressed != isDown else { return nil }
        isDown = isPressed
        return VoiceKeyEvent(edge: isPressed ? .down : .up, timestamp: timestamp)
    }
}
