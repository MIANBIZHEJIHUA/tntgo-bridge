// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// One report-2 touchpad sample. The device sends one contact per report.
public struct TouchpadReport: Equatable, Sendable {
    public static let reportID: UInt8 = 2
    public static let payloadLength = 7

    public let contactID: UInt8
    public let tip: Bool
    public let confidence: Bool
    public let x: Double
    public let y: Double
    public let scanTime: UInt16
    public let contactCount: UInt8
    /// The physical touchpad button (the HID "Pointer" bit in this report).
    public let pointer: Bool

    public init?(
        contactID: UInt8,
        tip: Bool,
        confidence: Bool,
        x: Double,
        y: Double,
        scanTime: UInt16,
        contactCount: UInt8,
        pointer: Bool
    ) {
        self.contactID = contactID
        self.tip = tip
        self.confidence = confidence
        self.x = x
        self.y = y
        self.scanTime = scanTime
        self.contactCount = contactCount
        self.pointer = pointer
    }

    public init?(payload: [UInt8]) {
        guard payload.count >= Self.payloadLength else { return nil }
        contactID = payload[0] >> 4
        confidence = payload[0] & 0x01 != 0
        tip = payload[0] & 0x02 != 0
        x = Double(UInt16(payload[1]) | (UInt16(payload[2] & 0x0F) << 8))
        y = Double(UInt16(payload[2] >> 4) | (UInt16(payload[3]) << 4))
        scanTime = UInt16(payload[4]) | (UInt16(payload[5]) << 8)
        contactCount = payload[6] & 0x0F
        pointer = payload[6] & 0x80 != 0
    }
}
