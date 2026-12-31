// SPDX-License-Identifier: GPL-3.0-only
import Foundation

public enum ThreeFingerDragEvent: Equatable, Sendable {
    case began(dx: Double, dy: Double, timestamp: TimeInterval)
    case moved(dx: Double, dy: Double, timestamp: TimeInterval)
    case ended(timestamp: TimeInterval)
    case cancelled(timestamp: TimeInterval)
}

public struct ThreeFingerDragConfiguration: Equatable, Sendable {
    public var isEnabled: Bool
    /// Total centroid travel (in touchpad units) needed before the drag starts.
    /// This prevents resting fingers or sensor jitter from pressing the button.
    public var startThreshold: Double
    public var movementEpsilon: Double
    /// A single-frame jump larger than this is treated as a bad coordinate and
    /// re-anchored instead of moving the pointer across the screen.
    public var maximumJump: Double

    public init(
        isEnabled: Bool = true,
        startThreshold: Double = 3.0,
        movementEpsilon: Double = 0.01,
        maximumJump: Double = 500
    ) {
        self.isEnabled = isEnabled
        self.startThreshold = startThreshold
        self.movementEpsilon = movementEpsilon
        self.maximumJump = maximumJump
    }
}

/// Emulates macOS's three-finger drag from complete touchpad frames: three
/// fingers move the pointer while holding the left mouse button, so windows
/// can be dragged and text selected without a physical click.
///
/// The device only reports raw contacts; it cannot hand them to macOS's native
/// trackpad drag service. The app therefore translates the three-finger
/// movement into held left-button drag events at the app layer. Four or more
/// fingers belong to the system gestures, so this engine ignores them and
/// waits until the hand is lifted before accepting a new three-finger drag.
public struct ThreeFingerDragEngine {
    public var configuration: ThreeFingerDragConfiguration

    private struct Candidate {
        let ids: Set<UInt8>
        let baseline: [UInt8: (x: Double, y: Double)]
    }

    private struct Active {
        let trackedIDs: Set<UInt8>
        var lastPositions: [UInt8: (x: Double, y: Double)]
    }

    private var candidate: Candidate?
    private var active: Active?
    private var suppressUntilBelowThree = false

    public init(configuration: ThreeFingerDragConfiguration = ThreeFingerDragConfiguration()) {
        self.configuration = configuration
    }

    /// True while the left-button drag is being held by three fingers.
    public var isActive: Bool { active != nil }

    public mutating func reset(at timestamp: TimeInterval) -> [ThreeFingerDragEvent] {
        let wasActive = active != nil
        candidate = nil
        active = nil
        suppressUntilBelowThree = false
        return wasActive ? [.cancelled(timestamp: timestamp)] : []
    }

    public mutating func process(_ frame: TouchpadFrame) -> [ThreeFingerDragEvent] {
        let now = frame.timestamp
        let positions = Dictionary(
            uniqueKeysWithValues: frame.contacts.map { ($0.id, ($0.x, $0.y)) }
        )
        let ids = Set(positions.keys)
        let count = ids.count

        if !configuration.isEnabled {
            candidate = nil
            suppressUntilBelowThree = false
            if active != nil {
                active = nil
                return [.cancelled(timestamp: now)]
            }
            return []
        }

        if var current = active {
            if current.trackedIDs.isSubset(of: ids) {
                let delta = centroidDelta(
                    ids: current.trackedIDs,
                    from: current.lastPositions,
                    to: positions
                )
                let jumped = hasJump(
                    ids: current.trackedIDs,
                    from: current.lastPositions,
                    to: positions
                )
                current.lastPositions = positions
                active = current
                guard !jumped, hypot(delta.dx, delta.dy) >= configuration.movementEpsilon else {
                    return []
                }
                return [.moved(dx: delta.dx, dy: delta.dy, timestamp: now)]
            }

            // Any of the original three fingers lifting ends the drag. Extra
            // fingers that joined during the drag must not start a new system
            // gesture until the whole hand has lifted below three contacts.
            active = nil
            candidate = nil
            suppressUntilBelowThree = count >= 3
            return [.ended(timestamp: now)]
        }

        if suppressUntilBelowThree {
            candidate = nil
            if count < 3 { suppressUntilBelowThree = false }
            return []
        }

        if count > 3 {
            // Four/five fingers are a system gesture. Even when one finger
            // lifts early, do not reinterpret the leftover three as a drag.
            candidate = nil
            suppressUntilBelowThree = true
            return []
        }

        guard count == 3 else {
            candidate = nil
            return []
        }

        guard let current = candidate, current.ids == ids else {
            candidate = Candidate(ids: ids, baseline: positions)
            return []
        }

        let delta = centroidDelta(ids: ids, from: current.baseline, to: positions)
        if hasJump(ids: ids, from: current.baseline, to: positions)
            || hypot(delta.dx, delta.dy) > configuration.maximumJump {
            candidate = Candidate(ids: ids, baseline: positions)
            return []
        }

        guard hypot(delta.dx, delta.dy) >= configuration.startThreshold else { return [] }

        active = Active(trackedIDs: ids, lastPositions: positions)
        candidate = nil
        return [.began(dx: delta.dx, dy: delta.dy, timestamp: now)]
    }

    private func centroidDelta(
        ids: Set<UInt8>,
        from: [UInt8: (x: Double, y: Double)],
        to: [UInt8: (x: Double, y: Double)]
    ) -> (dx: Double, dy: Double) {
        var sumX = 0.0
        var sumY = 0.0
        var count = 0
        for id in ids {
            guard let start = from[id], let end = to[id] else { continue }
            sumX += end.x - start.x
            sumY += end.y - start.y
            count += 1
        }
        guard count > 0 else { return (0, 0) }
        return (sumX / Double(count), sumY / Double(count))
    }

    private func hasJump(
        ids: Set<UInt8>,
        from: [UInt8: (x: Double, y: Double)],
        to: [UInt8: (x: Double, y: Double)]
    ) -> Bool {
        for id in ids {
            guard let start = from[id], let end = to[id] else { continue }
            if hypot(end.x - start.x, end.y - start.y) > configuration.maximumJump {
                return true
            }
        }
        return false
    }
}
