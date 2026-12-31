// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
@testable import TNTGoCore

@Suite("Three-finger drag")
struct ThreeFingerDragTests {
    private typealias Contact = (UInt8, Double, Double)

    private func frame(_ timestamp: TimeInterval, _ contacts: [Contact]) -> TouchpadFrame {
        TouchpadFrame(
            scanTime: UInt16(truncatingIfNeeded: Int(timestamp * 1000)),
            timestamp: timestamp,
            contacts: contacts.map { TouchContact(id: $0.0, x: $0.1, y: $0.2) }
        )
    }

    private func fingers(dx: Double = 0, dy: Double = 0, spread: Double = 0) -> [Contact] {
        [
            (0, 800 - spread + dx, 900 - spread + dy),
            (1, 1400 + dx, 900 + dy),
            (2, 1100 + dx, 1400 + spread + dy),
        ]
    }

    private func feed(
        _ frames: [TouchpadFrame],
        into engine: inout ThreeFingerDragEngine
    ) -> [ThreeFingerDragEvent] {
        var events: [ThreeFingerDragEvent] = []
        for frame in frames {
            events.append(contentsOf: engine.process(frame))
        }
        return events
    }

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
            return frame(time, contacts)
        }
    }

    @Test func restingThreeFingersDoNotPressOrClick() {
        var engine = ThreeFingerDragEngine()
        var frames: [TouchpadFrame] = []
        for step in 0..<12 {
            frames.append(frame(Double(step) * 0.008, fingers(dx: Double(step) * 0.1, dy: 0)))
        }
        frames.append(frame(0.1, []))
        #expect(feed(frames, into: &engine) == [])
        #expect(!engine.isActive)
    }

    @Test func threeFingerMovementBeginsMovesAndEndsOnLift() {
        var engine = ThreeFingerDragEngine()
        var frames: [TouchpadFrame] = [frame(0.01, fingers())]
        var t = 0.018
        for step in 1...10 {
            let d = Double(step) * 4
            frames.append(frame(t, fingers(dx: d, dy: d * 0.5)))
            t += 0.008
        }
        frames.append(frame(t, Array(fingers(dx: 40, dy: 20).dropLast())))

        let events = feed(frames, into: &engine)
        guard case .began(let bx, let by, _) = try? #require(events.first) else {
            Issue.record("expected a began event, got \(events)")
            return
        }
        #expect(bx == 4)
        #expect(by == 2)
        let moved = events.compactMap { event -> (Double, Double)? in
            if case .moved(let dx, let dy, _) = event { return (dx, dy) }
            return nil
        }
        #expect(!moved.isEmpty)
        let totalX = bx + moved.reduce(0) { $0 + $1.0 }
        #expect(abs(totalX - 40) < 0.001)
        guard case .ended = events.last else {
            Issue.record("expected ended, got \(String(describing: events.last))")
            return
        }
        #expect(!engine.isActive)
    }

    @Test func liftingOneFingerEndsDragAndReleases() {
        var engine = ThreeFingerDragEngine()
        var frames: [TouchpadFrame] = []
        var t = 0.01
        frames.append(frame(t, fingers()))
        t += 0.008
        frames.append(frame(t, fingers(dx: 10)))
        t += 0.008
        frames.append(frame(t, fingers(dx: 20)))
        t += 0.008
        frames.append(frame(t, Array(fingers(dx: 20).dropLast())))
        let events = feed(frames, into: &engine)
        #expect(events.contains { if case .began = $0 { return true } else { return false } })
        guard case .ended = events.last else {
            Issue.record("expected ended after a finger lifts, got \(events)")
            return
        }
        #expect(!engine.isActive)
    }

    @Test func resetDuringDragCancelsAndReleases() {
        var engine = ThreeFingerDragEngine()
        _ = engine.process(frame(0.01, fingers()))
        _ = engine.process(frame(0.018, fingers(dx: 10)))
        #expect(engine.isActive)
        let events = engine.reset(at: 0.03)
        #expect(events == [.cancelled(timestamp: 0.03)])
        #expect(!engine.isActive)
        #expect(engine.reset(at: 0.04) == [])
    }

    @Test func fourFingersAreNeverADrag() {
        var engine = ThreeFingerDragEngine()
        var frames: [TouchpadFrame] = []
        for step in 0..<8 {
            var contacts = fingers(dx: Double(step) * 30)
            contacts.append((3, 1800 + Double(step) * 30, 1400))
            frames.append(frame(0.01 + Double(step) * 0.008, contacts))
        }
        frames.append(frame(0.08, fingers(dx: 210)))
        frames.append(frame(0.09, []))
        #expect(feed(frames, into: &engine) == [])
    }

    @Test func extraFingerDuringDragKeepsTrackingOriginalThree() {
        var engine = ThreeFingerDragEngine()
        var frames: [TouchpadFrame] = [
            frame(0.010, fingers()),
            frame(0.018, fingers(dx: 10)),
        ]
        var withFourth = fingers(dx: 20)
        withFourth.append((3, 1900, 1400))
        frames.append(frame(0.026, withFourth))
        var movedFourth = fingers(dx: 30)
        movedFourth.append((3, 1950, 1400))
        frames.append(frame(0.034, movedFourth.dropLast() + [(3, 1950, 1400)]))
        // Lifting one of the original fingers ends the drag; the leftover three
        // contacts must not immediately start another drag.
        frames.append(frame(0.042, Array(movedFourth.dropFirst())))
        frames.append(frame(0.050, Array(movedFourth.dropFirst().dropFirst())))
        frames.append(frame(0.058, []))

        let events = feed(frames, into: &engine)
        #expect(events.filter { if case .began = $0 { return true } else { return false } }.count == 1)
        let moved = events.compactMap { event -> Double? in
            if case .moved(let dx, _, _) = event { return dx }
            return nil
        }
        #expect(abs(moved.reduce(0, +) - 20) < 0.001)
        guard case .ended = events.last else {
            Issue.record("expected one ended after original finger lifted, got \(events)")
            return
        }
    }

    @Test func coordinateJumpIsIgnoredAndReanchored() {
        var engine = ThreeFingerDragEngine()
        let frames: [TouchpadFrame] = [
            frame(0.010, fingers()),
            frame(0.018, fingers(dx: 10)),
            frame(0.026, fingers(dx: 900)),
            frame(0.034, fingers(dx: 910)),
        ]
        let events = feed(frames, into: &engine)
        guard case .began(let bx, _, _) = events.first else {
            Issue.record("expected began, got \(events)")
            return
        }
        let moved = events.compactMap { event -> Double? in
            if case .moved(let dx, _, _) = event { return dx }
            return nil
        }
        #expect(bx == 10)
        #expect(moved == [10])
    }

    @Test func disabledEngineEmitsNothingAndCancelsActiveDrag() {
        var configuration = ThreeFingerDragConfiguration()
        var engine = ThreeFingerDragEngine(configuration: configuration)
        _ = engine.process(frame(0.01, fingers()))
        _ = engine.process(frame(0.018, fingers(dx: 10)))
        #expect(engine.isActive)
        configuration.isEnabled = false
        engine.configuration = configuration
        let events = engine.process(frame(0.026, fingers(dx: 20)))
        #expect(events == [.cancelled(timestamp: 0.026)])
        #expect(!engine.isActive)
    }

    @Test func realThreeFingerCaptureBecomesACompletedDrag() throws {
        var engine = ThreeFingerDragEngine()
        let events = feed(try recordedFrames("three_right_a"), into: &engine)
        guard case .began(let bx, let by, _) = events.first else {
            Issue.record("expected a drag to begin from the real capture, got \(events)")
            return
        }
        #expect(bx > 0)
        #expect(!engine.isActive)
        guard case .ended = events.last else {
            Issue.record("expected the real drag to end on lift, got \(events)")
            return
        }
        let total = events.reduce(into: (dx: bx, dy: by)) { total, event in
            if case .moved(let dx, let dy, _) = event {
                total.dx += dx
                total.dy += dy
            }
        }
        #expect(total.dx > 400)
    }
}
