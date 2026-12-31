// SPDX-License-Identifier: GPL-3.0-only
import Testing
@testable import TNTGoCore

@Suite("Touchpad")
struct TouchpadTests {
    private func touch(
        id: UInt8 = 0,
        x: Double,
        y: Double = 100,
        tip: Bool = true,
        count: UInt8 = 1,
        pointer: Bool = false
    ) -> TouchpadReport {
        TouchpadReport(
            contactID: id,
            tip: tip,
            confidence: true,
            x: x,
            y: y,
            scanTime: 0,
            contactCount: count,
            pointer: pointer
        )!
    }

    @Test func reportDecodesPackedTwelveBitCoordinatesAndButton() throws {
        let payload: [UInt8] = [0x33, 0xBC, 0x6A, 0x45, 0x34, 0x12, 0x82]
        let report = try #require(TouchpadReport(payload: payload))
        #expect(report.contactID == 3)
        #expect(report.tip)
        #expect(report.confidence)
        #expect(report.x == 0xABC)
        #expect(report.y == 0x456)
        #expect(report.scanTime == 0x1234)
        #expect(report.contactCount == 2)
        #expect(report.pointer)
        #expect(TouchpadReport(payload: [0, 1, 2]) == nil)
    }

    @Test func oneFingerMoveThenTapBecomesLeftClick() {
        var engine = TouchpadEngine()
        #expect(engine.process(touch(x: 100), at: 0) == [])
        #expect(engine.process(touch(x: 120), at: 0.01) == [
            .move(dx: 20, dy: 0, timestamp: 0.01),
        ])
        #expect(engine.process(touch(x: 120, tip: false), at: 0.05) == [])
        #expect(engine.tick(at: 0.09) == [])
        #expect(engine.tick(at: 0.11) == [
            .click(.left, count: 1, timestamp: 0.11),
        ])
    }

    @Test func moveBeyondTapSlopDoesNotClick() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(x: 100), at: 0)
        #expect(engine.process(touch(x: 150), at: 0.02) == [
            .move(dx: 50, dy: 0, timestamp: 0.02),
        ])
        _ = engine.process(touch(x: 150, tip: false), at: 0.04)
        #expect(engine.tick(at: 0.2) == [])
    }

    @Test func twoFingerScrollAndResidualFingerGrace() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(id: 0, x: 100, y: 100), at: 0)
        _ = engine.process(touch(id: 1, x: 200, y: 100, count: 2), at: 0.005)
        for (i, t) in [0.015, 0.025, 0.035, 0.045].enumerated() {
            let report = touch(id: UInt8(i % 2), x: 100 + Double(i % 2) * 100 + 2, y: 100, count: 2)
            let events = engine.process(report, at: t)
            #expect(!events.contains { if case .move = $0 { return true } else { return false } })
        }
        _ = engine.process(touch(id: 0, x: 102, y: 100, count: 2), at: 0.05)
        let scroll = engine.process(touch(id: 1, x: 220, y: 100, count: 2), at: 0.06)
        #expect(scroll.contains { if case .scroll = $0 { return true } else { return false } })
        _ = engine.process(touch(id: 1, x: 220, tip: false, count: 1), at: 0.07)
        let residual = engine.process(touch(id: 0, x: 122, y: 100), at: 0.10)
        #expect(residual == [])
        let firstAfterGrace = engine.process(touch(id: 0, x: 127, y: 100), at: 0.21)
        #expect(firstAfterGrace == [])
        let afterGrace = engine.process(touch(id: 0, x: 132, y: 100), at: 0.22)
        #expect(afterGrace == [.move(dx: 5, dy: 0, timestamp: 0.22)])
        _ = engine.process(touch(id: 0, x: 132, tip: false), at: 0.23)
        #expect(engine.tick(at: 0.4) == [])
    }

    @Test func twoFingerTapBecomesRightClickAfterGroupingDelay() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(id: 0, x: 100, y: 100), at: 0)
        _ = engine.process(touch(id: 1, x: 200, y: 100, count: 2), at: 0.005)
        _ = engine.process(touch(id: 0, x: 100, tip: false, count: 1), at: 0.03)
        #expect(engine.process(touch(id: 1, x: 200, tip: false, count: 0), at: 0.035) == [])
        #expect(engine.tick(at: 0.07) == [])
        #expect(engine.tick(at: 0.09) == [.click(.right, count: 1, timestamp: 0.09)])
    }

    @Test func physicalButtonClickAndDrag() {
        var engine = TouchpadEngine()
        #expect(engine.process(touch(x: 100, tip: false, count: 0, pointer: true), at: 0) == [
            .buttonDown(.left, timestamp: 0),
        ])
        #expect(engine.process(touch(x: 100, tip: false, count: 0, pointer: false), at: 0.03) == [
            .buttonUp(.left, timestamp: 0.03),
        ])
        _ = engine.process(touch(x: 100, y: 100, pointer: false), at: 0.1)
        #expect(engine.process(touch(x: 100, y: 100, pointer: true), at: 0.11) == [
            .buttonDown(.left, timestamp: 0.11),
        ])
        #expect(engine.process(touch(x: 110, y: 100, pointer: true), at: 0.12) == [
            .move(dx: 10, dy: 0, timestamp: 0.12),
        ])
        #expect(engine.process(touch(x: 110, y: 100, tip: false, pointer: false), at: 0.13) == [
            .buttonUp(.left, timestamp: 0.13),
        ])
        #expect(engine.tick(at: 0.3) == [])
    }

    @Test func twoFingerPhysicalClickIsRightClickAndNotTap() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(id: 0, x: 100), at: 0)
        _ = engine.process(touch(id: 1, x: 200, count: 2), at: 0.01)
        #expect(engine.process(touch(id: 1, x: 200, count: 2, pointer: true), at: 0.02) == [
            .buttonDown(.right, timestamp: 0.02),
            .buttonUp(.right, timestamp: 0.02),
        ])
        #expect(engine.process(touch(id: 1, x: 200, count: 2, pointer: false), at: 0.03) == [])
        _ = engine.process(touch(id: 0, x: 100, tip: false), at: 0.04)
        _ = engine.process(touch(id: 1, x: 200, tip: false), at: 0.041)
        #expect(engine.tick(at: 0.2) == [])
    }

    @Test func resetReleasesHeldPhysicalLeftButton() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(x: 100), at: 0)
        #expect(engine.process(touch(x: 100, pointer: true), at: 0.01) == [
            .buttonDown(.left, timestamp: 0.01),
        ])
        #expect(engine.reset(at: 0.02) == [.buttonUp(.left, timestamp: 0.02)])
        #expect(engine.tick(at: 1) == [])
    }

    @Test func jumpIsIgnoredAndReanchored() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(x: 100), at: 0)
        #expect(engine.process(touch(x: 1000), at: 0.01) == [])
        #expect(engine.process(touch(x: 1005), at: 0.02) == [
            .move(dx: 5, dy: 0, timestamp: 0.02),
        ])
    }

    @Test func missingReleaseReportExpiresIntoClick() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(x: 100), at: 0)
        #expect(engine.tick(at: 0.2) == [])
        #expect(engine.tick(at: 0.26) == [.click(.left, count: 1, timestamp: 0.26)])
    }

    @Test func secondTapFlushesPendingFirstTapAsSeparateClick() {
        var engine = TouchpadEngine()
        _ = engine.process(touch(x: 100), at: 0)
        _ = engine.process(touch(x: 100, tip: false), at: 0.03)
        #expect(engine.process(touch(x: 100), at: 0.06) == [
            .click(.left, count: 1, timestamp: 0.06),
        ])
        _ = engine.process(touch(x: 100, tip: false), at: 0.09)
        #expect(engine.tick(at: 0.12) == [])
        #expect(engine.tick(at: 0.15) == [.click(.left, count: 1, timestamp: 0.15)])
    }
}
