// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import TNTGoCore

@Suite("Multi-touch gesture stream")
struct MultiTouchGestureTests {
    private typealias Contact = (UInt8, Double, Double)

    private func frame(
        _ timestamp: TimeInterval,
        _ contacts: [Contact],
        scanTime: UInt16 = 0
    ) -> TouchpadFrame {
        TouchpadFrame(
            scanTime: scanTime,
            timestamp: timestamp,
            contacts: contacts.map { TouchContact(id: $0.0, x: $0.1, y: $0.2) }
        )
    }

    private func report(
        id: UInt8,
        x: Double,
        y: Double,
        tip: Bool = true,
        scan: UInt16
    ) -> TouchpadReport {
        TouchpadReport(
            contactID: id,
            tip: tip,
            confidence: true,
            x: x,
            y: y,
            scanTime: scan,
            contactCount: 1,
            pointer: false
        )!
    }

    private func feed(
        _ frames: [TouchpadFrame],
        into engine: inout MultiTouchGestureEngine
    ) -> [SystemGestureUpdate] {
        var updates: [SystemGestureUpdate] = []
        for frame in frames {
            updates.append(contentsOf: engine.process(frame))
        }
        return updates
    }

    private func withLift(_ frames: [TouchpadFrame]) -> [TouchpadFrame] {
        var result = frames
        let time = (frames.last?.timestamp ?? 0) + 0.01
        result.append(frame(time, []))
        return result
    }

    /// Rest three or more fingers for 80 ms, then translate them by (dx, dy)
    /// over twelve frames. An empty frame lifts all fingers at the end.
    private func swipeFrames(
        base: [Contact],
        dx: Double,
        dy: Double,
        steps: Int = 12,
        scale: Double = 1
    ) -> [TouchpadFrame] {
        let n = Double(base.count)
        let centerX = base.reduce(0) { $0 + $1.1 } / n
        let centerY = base.reduce(0) { $0 + $1.2 } / n
        var frames: [TouchpadFrame] = []
        var time = 0.01
        for _ in 0..<8 {
            frames.append(frame(time, base))
            time += 0.01
        }
        for step in 1...steps {
            let f = Double(step) / Double(steps)
            let moved = base.map { id, x, y in
                (
                    id,
                    centerX + (x - centerX) * scale + dx * f,
                    centerY + (y - centerY) * scale + dy * f
                )
            }
            frames.append(frame(time, moved))
            time += 0.01
        }
        return withLift(frames)
    }

    private func pinchFrames(base: [Contact], finalScale: Double) -> [TouchpadFrame] {
        let n = Double(base.count)
        let centerX = base.reduce(0) { $0 + $1.1 } / n
        let centerY = base.reduce(0) { $0 + $1.2 } / n
        var frames: [TouchpadFrame] = []
        var time = 0.01
        for _ in 0..<8 {
            frames.append(frame(time, base))
            time += 0.01
        }
        for step in 1...8 {
            let f = Double(step) / 8
            let factor = 1 + (finalScale - 1) * f
            let moved = base.map { id, x, y in
                (id, centerX + (x - centerX) * factor, centerY + (y - centerY) * factor)
            }
            frames.append(frame(time, moved))
            time += 0.01
        }
        return withLift(frames)
    }

    // MARK: - Frame assembly

    @Test func frameAssemblerGroupsReportsByScanTime() {
        var assembler = TouchpadFrameAssembler()
        #expect(assembler.append(report(id: 0, x: 100, y: 200, scan: 100), at: 1.000) == nil)
        #expect(assembler.append(report(id: 1, x: 300, y: 400, scan: 100), at: 1.007) == nil)
        let first = assembler.append(report(id: 0, x: 110, y: 210, scan: 200), at: 1.014)
        #expect(first?.scanTime == 100)
        #expect(first?.timestamp == 1.007)
        #expect(first?.contacts == [
            TouchContact(id: 0, x: 100, y: 200),
            TouchContact(id: 1, x: 300, y: 400),
        ])
        #expect(assembler.append(report(id: 1, x: 300, y: 400, tip: false, scan: 200), at: 1.021) == nil)
        let second = assembler.flush()
        #expect(second?.scanTime == 200)
        #expect(second?.contacts == [TouchContact(id: 0, x: 110, y: 210)])
        #expect(assembler.flush() == nil)
    }

    @Test func frameAssemblerSplitsRepeatedContactAndFlushesWhenIdle() {
        var assembler = TouchpadFrameAssembler()
        _ = assembler.append(report(id: 0, x: 10, y: 20, scan: 7), at: 1.0)
        let closed = assembler.append(report(id: 0, x: 30, y: 40, scan: 7), at: 1.007)
        #expect(closed?.contacts == [TouchContact(id: 0, x: 10, y: 20)])
        #expect(assembler.flushIfIdle(at: 1.020) == nil)
        let idle = assembler.flushIfIdle(at: 1.040, timeout: 0.028)
        #expect(idle?.contacts == [TouchContact(id: 0, x: 30, y: 40)])
        #expect(idle?.timestamp == 1.007)
        #expect(assembler.flushIfIdle(at: 2.0) == nil)
    }

    // MARK: - Streaming swipes

    @Test func threeFingerSwipesStreamBeganChangedEnded() {
        let base: [Contact] = [(0, 800, 900), (1, 1350, 650), (2, 1900, 1000)]
        let cases: [(dx: Double, dy: Double, axis: SystemSwipeAxis, direction: SystemSwipeDirection)] = [
            (-450, 0, .horizontal, .left),
            (450, 0, .horizontal, .right),
            (0, -300, .vertical, .up),
            (0, 300, .vertical, .down),
        ]
        for item in cases {
            var engine = MultiTouchGestureEngine()
            let updates = feed(swipeFrames(base: base, dx: item.dx, dy: item.dy), into: &engine)
            let expected = SystemGestureKind.swipe(axis: item.axis, direction: item.direction, fingers: 3)
            #expect(updates.first?.kind == expected)
            #expect(updates.first?.phase == .began)
            #expect(updates.last?.phase == .ended)
            #expect(updates.filter { $0.phase == .changed }.count >= 2)
            #expect(updates.allSatisfy { $0.kind == expected })
            #expect(zip(updates.dropFirst(), updates).allSatisfy { $0.progress >= $1.progress - 0.0001 })
            #expect((updates.last?.progress ?? 0) > 0.5)
        }
    }

    @Test func stationaryOrShortTouchDoesNotStartAGesture() {
        let base: [Contact] = [(0, 800, 900), (1, 1350, 650), (2, 1900, 1000)]
        var engine = MultiTouchGestureEngine()
        var still: [TouchpadFrame] = []
        var time = 0.01
        for _ in 0..<12 {
            still.append(frame(time, base))
            time += 0.01
        }
        #expect(feed(withLift(still), into: &engine) == [])

        var shortEngine = MultiTouchGestureEngine()
        let shortFrames = swipeFrames(base: base, dx: 35, dy: 0)
        #expect(feed(shortFrames, into: &shortEngine) == [])
    }

    @Test func slidingBackCancelsTheGesture() {
        let base: [Contact] = [(0, 800, 900), (1, 1350, 650), (2, 1900, 1000)]
        var frames: [TouchpadFrame] = []
        var time = 0.01
        for _ in 0..<8 {
            frames.append(frame(time, base)); time += 0.01
        }
        for step in 1...8 {
            let dx = 300 * Double(step) / 8
            frames.append(frame(time, base.map { ($0.0, $0.1 + dx, $0.2) }))
            time += 0.01
        }
        for step in 1...8 {
            let dx = 300 * (1 - Double(step) / 8)
            frames.append(frame(time, base.map { ($0.0, $0.1 + dx, $0.2) }))
            time += 0.01
        }
        frames = withLift(frames)

        var engine = MultiTouchGestureEngine()
        let updates = feed(frames, into: &engine)
        let expected = SystemGestureKind.swipe(axis: .horizontal, direction: .right, fingers: 3)
        #expect(updates.first?.phase == .began)
        #expect(updates.first?.kind == expected)
        #expect(updates.last?.phase == .cancelled)
        #expect((updates.last?.progress ?? 1) <= 0.04)
        #expect(updates.filter { $0.phase == .changed }.count >= 3)
    }

    @Test func resetDuringLiveGestureEmitsCancellation() {
        let base: [Contact] = [(0, 800, 900), (1, 1350, 650), (2, 1900, 1000)]
        var engine = MultiTouchGestureEngine()
        var started: SystemGestureUpdate?
        var lastTime = 0.0
        for frame in swipeFrames(base: base, dx: 450, dy: 0) {
            lastTime = frame.timestamp
            let updates = engine.process(frame)
            if let first = updates.first, first.phase == .began {
                started = first
                break
            }
        }
        #expect(started?.kind == .swipe(axis: .horizontal, direction: .right, fingers: 3))
        let cancellation = engine.reset(at: lastTime + 0.01)
        #expect(cancellation.count == 1)
        #expect(cancellation.first?.phase == .cancelled)
        #expect(cancellation.first?.kind == started?.kind)
    }

    // MARK: - Four-finger swipes and pinch

    @Test func fourFingerSwipeWithSmallSpreadChangeStaysASwipe() {
        let base: [Contact] = [(0, 1000, 650), (1, 1700, 650), (2, 1000, 1150), (3, 1700, 1150)]
        var engine = MultiTouchGestureEngine()
        let updates = feed(swipeFrames(base: base, dx: 450, dy: 0, scale: 1.05), into: &engine)
        let expected = SystemGestureKind.swipe(axis: .horizontal, direction: .right, fingers: 4)
        #expect(updates.first?.kind == expected)
        #expect(updates.last?.phase == .ended)
        #expect(updates.allSatisfy { $0.kind == expected })
        #expect((updates.last?.progress ?? 0) > 0.5)
    }

    @Test func fourFingerPinchStreamsInwardAndOutward() {
        let base: [Contact] = [(0, 1000, 650), (1, 1700, 650), (2, 1000, 1150), (3, 1700, 1150)]
        for (scale, direction) in [(0.75, SystemPinchDirection.inward), (1.25, SystemPinchDirection.outward)] {
            var engine = MultiTouchGestureEngine()
            let updates = feed(pinchFrames(base: base, finalScale: scale), into: &engine)
            let expected = SystemGestureKind.pinch(direction: direction, fingers: 4)
            #expect(updates.first?.kind == expected)
            #expect(updates.first?.phase == .began)
            #expect(updates.last?.phase == .ended)
            #expect(updates.allSatisfy { $0.kind == expected })
            #expect(updates.filter { $0.phase == .changed }.count >= 2)
            #expect((updates.last?.progress ?? 0) > 0.6)
        }
    }

    @Test func fiveFingersAndDisabledFingerCountsDoNotStreamGestures() {
        let five: [Contact] = [
            (0, 600, 500), (1, 1100, 400), (2, 1600, 500), (3, 1100, 1000), (4, 1100, 1300),
        ]
        var fiveEngine = MultiTouchGestureEngine()
        #expect(feed(swipeFrames(base: five, dx: 600, dy: 0), into: &fiveEngine) == [])

        let three: [Contact] = [(0, 800, 900), (1, 1350, 650), (2, 1900, 1000)]
        var threeOff = MultiTouchGestureEngine(configuration: MultiTouchGestureConfiguration(
            threeFingerGesturesEnabled: false
        ))
        #expect(feed(swipeFrames(base: three, dx: 450, dy: 0), into: &threeOff) == [])

        let four: [Contact] = [(0, 1000, 650), (1, 1700, 650), (2, 1000, 1150), (3, 1700, 1150)]
        var fourOff = MultiTouchGestureEngine(configuration: MultiTouchGestureConfiguration(
            fourFingerGesturesEnabled: false
        ))
        #expect(feed(swipeFrames(base: four, dx: 450, dy: 0), into: &fourOff) == [])
    }

    @Test func sequentialLandingSettlesBeforeMeasurementsStart() {
        let p0: Contact = (0, 800, 900)
        let p1: Contact = (1, 1350, 650)
        let p2: Contact = (2, 1900, 1000)
        let p3: Contact = (3, 1200, 1250)
        var frames: [TouchpadFrame] = []
        var time = 0.01
        frames.append(frame(time, [p0])); time += 0.01
        frames.append(frame(time, [p0, p1])); time += 0.02
        frames.append(frame(time, [p0, p1, p2])); time += 0.02
        frames.append(frame(time, [p0, p1, p2, p3])); time += 0.02

        let landed: [Contact] = [(0, 880, 900), (1, 1430, 650), (2, 1980, 1000), (3, 1280, 1250)]
        for _ in 0..<7 {
            frames.append(frame(time, landed))
            time += 0.01
        }
        for step in 1...10 {
            let dy = -28 * Double(step)
            frames.append(frame(time, landed.map { ($0.0, $0.1, $0.2 + dy) }))
            time += 0.01
        }
        frames = withLift(frames)

        var engine = MultiTouchGestureEngine()
        let updates = feed(frames, into: &engine)
        let expected = SystemGestureKind.swipe(axis: .vertical, direction: .up, fingers: 4)
        #expect(updates.first?.kind == expected)
        #expect(updates.first?.phase == .began)
        #expect(updates.last?.phase == .ended)
        // The pre-settle landing displacement (+80 x) must not affect the swipe.
        #expect(updates.allSatisfy { $0.kind == expected })
    }

    // MARK: - Real device captures

    private func recordedFrames(_ name: String) throws -> [TouchpadFrame] {
        let url = try #require(Bundle.module.url(
            forResource: name,
            withExtension: "json",
            subdirectory: "Fixtures"
        ))
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let rawFrames = try #require(object?["frames"] as? [[Any]])
        return rawFrames.enumerated().compactMap { index, entry in
            guard entry.count == 2, let time = entry[0] as? Double,
                  let map = entry[1] as? [String: [Int]] else { return nil }
            let contacts = map.compactMap { key, value -> Contact? in
                guard let id = UInt8(key), value.count == 2 else { return nil }
                return (id, Double(value[0]), Double(value[1]))
            }.sorted { $0.0 < $1.0 }
            return frame(time, contacts, scanTime: UInt16(index & 0xffff))
        }
    }

    private func fixtureUpdates(_ name: String) throws -> [SystemGestureUpdate] {
        var engine = MultiTouchGestureEngine()
        return feed(try recordedFrames(name), into: &engine)
    }

    @Test func realCaptureThreeFingerSwipes() throws {
        let up = try fixtureUpdates("three_up")
        #expect(up.first?.phase == .began)
        #expect(up.first?.kind == .swipe(axis: .vertical, direction: .up, fingers: 3))
        #expect(up.last?.phase == .cancelled)
        #expect(up.contains { $0.phase == .changed && $0.progress > 1.5 })

        let right = try fixtureUpdates("three_right_a")
        #expect(right.first?.phase == .began)
        #expect(right.first?.kind == .swipe(axis: .horizontal, direction: .right, fingers: 3))
        #expect(right.last?.phase == .ended)
        #expect((right.last?.progress ?? 0) > 0.6)
    }

    @Test func realCaptureFourFingerSwipes() throws {
        let up = try fixtureUpdates("four_up")
        #expect(up.first?.phase == .began)
        #expect(up.first?.kind == .swipe(axis: .vertical, direction: .up, fingers: 4))
        #expect(up.last?.phase == .cancelled)

        for name in ["four_mixed", "four_right"] {
            let updates = try fixtureUpdates(name)
            #expect(updates.first?.phase == .began)
            #expect(updates.first?.kind == .swipe(axis: .horizontal, direction: .right, fingers: 4))
            #expect(updates.last?.phase == .ended)
            #expect((updates.last?.progress ?? 0) > 0.5)
            #expect(!updates.contains { if case .pinch = $0.kind { return true } else { return false } })
        }

        let short = try fixtureUpdates("four_short")
        #expect(short.first?.kind == .swipe(axis: .horizontal, direction: .right, fingers: 4))
        #expect(short.last?.phase == .ended)
    }

    @Test func realCaptureFiveFingerSwipeIsIgnored() throws {
        #expect(try fixtureUpdates("five_swipe") == [])
    }
}
