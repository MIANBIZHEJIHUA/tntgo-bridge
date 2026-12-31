// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// A privacy-filtered raw HID report prepared for diagnostic logging.
///
/// `tokens` contains lowercase two-digit hex strings for bytes that may be
/// logged, or `nil` for redacted bytes (`**`). Keyboard reports keep only the
/// voice-key byte; every other byte is redacted.
public struct HIDRawLogEntry: Equatable, Sendable {
    public let reportID: UInt8
    public let tokens: [String?]
    public let originalLength: Int
    public let redacted: Bool
    public let malformed: Bool

    public init(
        reportID: UInt8,
        tokens: [String?],
        originalLength: Int,
        redacted: Bool = false,
        malformed: Bool = false
    ) {
        self.reportID = reportID
        self.tokens = tokens
        self.originalLength = originalLength
        self.redacted = redacted
        self.malformed = malformed
    }

    public var byteString: String {
        tokens.map { $0 ?? "**" }.joined(separator: " ")
    }
}

/// Decides which HID reports are safe and useful to record when the user
/// enables raw HID diagnostics. Only three whitelisted report IDs are eligible:
/// touchpad (2), consumer control (9), and boot keyboard (1) when it actually
/// contains the voice key. Boot keyboard reports are redacted so ordinary
/// keystrokes and modifiers are never written to disk.
public enum HIDLogPolicy {
    public static func rawEntry(reportID: UInt8, callbackBytes: [UInt8]) -> HIDRawLogEntry? {
        switch reportID {
        case TouchpadReport.reportID:
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: callbackBytes,
                expectedPayloadLength: TouchpadReport.payloadLength
            ) else {
                return malformed(reportID: reportID, callbackBytes: callbackBytes)
            }
            return HIDRawLogEntry(
                reportID: reportID,
                tokens: payload.map { hex($0) },
                originalLength: callbackBytes.count
            )

        case ConsumerControlReport.reportID:
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: callbackBytes,
                expectedPayloadLength: ConsumerControlReport.payloadLength
            ) else {
                return malformed(reportID: reportID, callbackBytes: callbackBytes)
            }
            return HIDRawLogEntry(
                reportID: reportID,
                tokens: payload.map { hex($0) },
                originalLength: callbackBytes.count
            )

        case BootKeyboardReport.reportID:
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: callbackBytes,
                expectedPayloadLength: BootKeyboardReport.payloadLength
            ), let report = BootKeyboardReport(payload: payload),
               report.usesVoiceKey else {
                return nil
            }
            // Payload layout: modifiers, reserved, then six key slots.
            // Keep only positions holding the voice usage; everything else
            // (including other simultaneous keys and modifiers) is redacted.
            var tokens: [String?] = [nil, nil]
            for index in 2..<BootKeyboardReport.payloadLength {
                tokens.append(payload[index] == BootKeyboardReport.voiceUsage ? hex(payload[index]) : nil)
            }
            return HIDRawLogEntry(
                reportID: reportID,
                tokens: tokens,
                originalLength: callbackBytes.count,
                redacted: true
            )

        default:
            return nil
        }
    }

    private static func malformed(reportID: UInt8, callbackBytes: [UInt8]) -> HIDRawLogEntry {
        HIDRawLogEntry(
            reportID: reportID,
            tokens: [],
            originalLength: callbackBytes.count,
            malformed: true
        )
    }

    private static func hex(_ byte: UInt8) -> String {
        String(format: "%02x", byte)
    }
}
