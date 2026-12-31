// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import TNTGoCore

@Suite("HID log policy")
struct HIDLogPolicyTests {
    @Test func touchpadReportIsRecordedWithoutReportIDByte() throws {
        let entry = try #require(HIDLogPolicy.rawEntry(
            reportID: 2,
            callbackBytes: [2, 0x41, 0x27, 0x26, 0x2f, 0x16, 0x88, 0x11]
        ))
        #expect(entry.reportID == 2)
        #expect(entry.tokens.count == 7)
        #expect(entry.tokens.first == "41")
        #expect(entry.byteString == "41 27 26 2f 16 88 11")
        #expect(!entry.malformed)
        #expect(!entry.redacted)
    }

    @Test func malformedTouchpadReportIsMarkedWithoutRawBytes() throws {
        let entry = try #require(HIDLogPolicy.rawEntry(reportID: 2, callbackBytes: [2, 1, 2]))
        #expect(entry.malformed)
        #expect(entry.tokens.isEmpty)
        #expect(entry.originalLength == 3)
        #expect(entry.byteString.isEmpty)
    }

    @Test func consumerReportIsRecorded() throws {
        let entry = try #require(HIDLogPolicy.rawEntry(reportID: 9, callbackBytes: [9, 0xe9, 0x00]))
        #expect(entry.tokens == ["e9", "00"])
        #expect(!entry.malformed)
    }

    @Test func plainTypingAndUnknownReportsAreNeverRecorded() {
        // Ordinary typing: report 1 without 0xAC in the six key slots.
        #expect(HIDLogPolicy.rawEntry(reportID: 1, callbackBytes: [1, 0x02, 0, 0x04, 0, 0, 0, 0, 0]) == nil)
        // 0xAC in the modifier byte must not be mistaken for the voice key.
        #expect(HIDLogPolicy.rawEntry(reportID: 1, callbackBytes: [1, 0xAC, 0, 0x04, 0, 0, 0, 0, 0]) == nil)
        // 0xAC in trailing padding must not count either.
        #expect(HIDLogPolicy.rawEntry(reportID: 1, callbackBytes: [1, 0, 0, 0x04, 0, 0, 0, 0, 0, 0xAC]) == nil)
        // Mouse fallback and unknown report IDs are never recorded.
        #expect(HIDLogPolicy.rawEntry(reportID: 10, callbackBytes: [10, 0, 0, 0, 0]) == nil)
        #expect(HIDLogPolicy.rawEntry(reportID: 0x5c, callbackBytes: [0x5c, 1, 2, 3]) == nil)
    }

    @Test func voiceKeyReportRedactsAllOtherBytes() throws {
        let entry = try #require(HIDLogPolicy.rawEntry(
            reportID: 1,
            callbackBytes: [1, 0x02, 0, 0x04, 0xAC, 0x1E, 0x1F, 0, 0]
        ))
        #expect(entry.redacted)
        #expect(!entry.malformed)
        #expect(entry.tokens == [nil, nil, nil, "ac", nil, nil, nil, nil])
        #expect(entry.byteString == "** ** ** ac ** ** ** **")
        // Other keys and the modifier must not survive in the rendered entry.
        #expect(!entry.byteString.contains("02"))
        #expect(!entry.byteString.contains("04"))
        #expect(!entry.byteString.contains("1e"))
    }

    @Test func malformedVoiceKeyReportIsNotLogged() {
        #expect(HIDLogPolicy.rawEntry(reportID: 1, callbackBytes: [1, 0, 0, 0xAC]) == nil)
    }
}
