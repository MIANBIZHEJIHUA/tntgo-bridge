// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import TNTGoCore

@Suite("Voice key")
struct VoiceKeyTests {
    @Test func bootKeyboardReportFindsVoiceUsageAmongNormalKeys() throws {
        let report = try #require(BootKeyboardReport(payload: [0, 0, 0x04, 0xAC, 0, 0, 0, 0]))
        #expect(report.keyUsages == [0x04, 0xAC])
        #expect(report.usesVoiceKey)
        #expect(report.modifiers == 0)
    }

    @Test func voiceDetectorEmitsOnlyEdges() throws {
        var detector = VoiceKeyDetector()
        let normal = try #require(BootKeyboardReport(payload: [0, 0, 0x04, 0, 0, 0, 0, 0]))
        let pressed = try #require(BootKeyboardReport(payload: [0, 0, 0x04, 0xAC, 0, 0, 0, 0]))

        #expect(detector.process(bootReport: normal, at: 1) == nil)
        #expect(detector.process(bootReport: pressed, at: 2) == VoiceKeyEvent(edge: .down, timestamp: 2))
        #expect(detector.process(bootReport: pressed, at: 2.01) == nil)
        #expect(detector.process(bootReport: normal, at: 2.02) == VoiceKeyEvent(edge: .up, timestamp: 2.02))
        #expect(detector.process(bootReport: normal, at: 2.03) == nil)
        #expect(detector.process(bootReport: pressed, at: 2.1) == VoiceKeyEvent(edge: .down, timestamp: 2.1))
        #expect(detector.reset(at: 2.2) == VoiceKeyEvent(edge: .up, timestamp: 2.2))
        #expect(detector.reset(at: 2.3) == nil)
    }

    @Test func consumerFallbackDoesNotDoubleFire() throws {
        var detector = VoiceKeyDetector()
        let boot = try #require(BootKeyboardReport(payload: [0, 0, 0xAC, 0, 0, 0, 0, 0]))
        let consumer = try #require(ConsumerControlReport(payload: [0xAC, 0x00]))

        #expect(detector.process(bootReport: boot, at: 1)?.edge == .down)
        #expect(detector.process(consumerReport: consumer, at: 1.001) == nil)
        let normal = BootKeyboardReport(modifiers: 0, keyUsages: [])
        #expect(detector.process(bootReport: normal, at: 1.2) == VoiceKeyEvent(edge: .up, timestamp: 1.2))
        #expect(detector.process(consumerReport: try #require(ConsumerControlReport(payload: [0, 0])), at: 1.201) == nil)
    }

    @Test func consumerVoiceUsageCanStandAlone() throws {
        var detector = VoiceKeyDetector()
        let consumer = try #require(ConsumerControlReport(payload: [0xAC, 0x00]))
        #expect(detector.process(consumerReport: consumer, at: 5)?.edge == .down)
        let other = try #require(ConsumerControlReport(payload: [0xE9, 0x00]))
        #expect(detector.process(consumerReport: other, at: 5.1) == nil)
        #expect(detector.reset(at: 5.2)?.edge == .up)
    }

    @Test func reportPayloadNormalizationWithAndWithoutID() {
        let payload: [UInt8] = [0, 0, 4, 0, 0, 0, 0, 0]
        #expect(HIDReportPayload.normalized(reportID: 1, callbackBytes: payload, expectedPayloadLength: 8) == payload)
        #expect(HIDReportPayload.normalized(reportID: 1, callbackBytes: [1] + payload, expectedPayloadLength: 8) == payload)
        #expect(HIDReportPayload.normalized(reportID: 1, callbackBytes: [2] + payload, expectedPayloadLength: 8) == nil)
        #expect(HIDReportPayload.normalized(reportID: 0, callbackBytes: payload, expectedPayloadLength: 8) == nil)
        #expect(HIDReportPayload.inferredReportID(callbackID: 0, bytes: [1] + payload) == 1)
        #expect(HIDReportPayload.inferredReportID(callbackID: 0, bytes: [2, 0, 1, 2, 3, 4, 5, 6]) == 2)
        #expect(HIDReportPayload.inferredReportID(callbackID: 1, bytes: payload) == 1)
    }

    @Test func defaultMappingIsF15() {
        #expect(KeyChord.f15.keyCode == 113)
        #expect(KeyChord.f15.displayName == "F15")
        #expect(KeyChord(keyCode: 8, modifiers: [.command, .shift]).displayName == "⇧⌘C")
        #expect(KeyChord(keyCode: 122).displayName == "F1")
        #expect(KeyChord(keyCode: 53).displayName == "Esc")
        #expect(KeyChord(keyCode: 36).displayName == "Return")
        #expect(KeyChord(keyCode: 48).displayName == "Tab")
    }

    @Test func mappingRoundTripsThroughJSON() throws {
        let original = KeyChord(keyCode: 113)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(KeyChord.self, from: data)
        #expect(decoded == original)
        #expect(decoded.displayName == "F15")
    }

    @Test func singleKeyPickerCatalogIsCompleteUniqueAndNamed() {
        let groups = KeyNames.selectableGroups
        let chords = groups.flatMap(\.chords)
        #expect(groups.count == 5)
        #expect(chords.count == 20 + 14 + 26 + 10 + 11)
        #expect(Set(chords).count == chords.count)
        #expect(chords.contains(.f15))
        #expect(chords.allSatisfy { !$0.displayName.hasPrefix("Key 0x") })
        #expect(chords.allSatisfy { $0.modifiers.isEmpty })
        for (index, chord) in KeyNames.functionKeys.enumerated() {
            #expect(chord.displayName == "F\(index + 1)")
        }
    }
}
