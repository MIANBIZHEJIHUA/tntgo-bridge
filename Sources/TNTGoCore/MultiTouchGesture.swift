// SPDX-License-Identifier: GPL-3.0-only
import Foundation

public enum SystemSwipeAxis: Equatable, Sendable {
    case horizontal
    case vertical
}

public enum SystemSwipeDirection: Equatable, Sendable {
    case left
    case right
    case up
    case down
}

public enum SystemPinchDirection: Equatable, Sendable {
    case inward
    case outward
}

/// The physical gesture a stream of system gesture updates describes.
public enum SystemGestureKind: Equatable, Sendable {
    case swipe(axis: SystemSwipeAxis, direction: SystemSwipeDirection, fingers: Int)
    case pinch(direction: SystemPinchDirection, fingers: Int)

    public var fingers: Int {
        switch self {
        case .swipe(_, _, let fingers): return fingers
        case .pinch(_, let fingers): return fingers
        }
    }
}

public enum SystemGesturePhase: Equatable, Sendable {
    case began
    case changed
    case ended
    case cancelled
}

/// One live update for a system gesture. `progress` is a non-negative
/// magnitude; the poster combines it with the direction in `kind`.
public struct SystemGestureUpdate: Equatable, Sendable {
    public let kind: SystemGestureKind
    public let phase: SystemGesturePhase
    public let progress: Double
    public let timestamp: TimeInterval

    public init(kind: SystemGestureKind, phase: SystemGesturePhase, progress: Double, timestamp: TimeInterval) {
        self.kind = kind
        self.phase = phase
        self.progress = progress
        self.timestamp = timestamp
    }
}

/// One contact inside a completed scan-time frame.
public struct TouchContact: Equatable, Sendable {
    public let id: UInt8
    public let x: Double
    public let y: Double

    public init(id: UInt8, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }
}

/// A full snapshot of the touchpad surface for one scan time.
public struct TouchpadFrame: Equatable, Sendable {
    public let scanTime: UInt16
    public let timestamp: TimeInterval
    public let contacts: [TouchContact]
    public let pointerDown: Bool

    public init(
        scanTime: UInt16,
        timestamp: TimeInterval,
        contacts: [TouchContact],
        pointerDown: Bool = false
    ) {
        self.scanTime = scanTime
        self.timestamp = timestamp
        self.contacts = contacts
        self.pointerDown = pointerDown
    }

    public var fingerCount: Int { contacts.count }
}

/// Reassembles the TNT Go's serial per-contact reports into complete frames.
///
/// Every scan time contains one report per active contact and all of them carry
/// the same ScanTime. A new ScanTime (or a repeated contact ID) closes the
/// previous frame. `flushIfIdle` closes the last frame when the device stops
/// reporting after a lift.
public struct TouchpadFrameAssembler {
    private var scanTime: UInt16?
    private var contacts: [UInt8: TouchContact] = [:]
    private var pointerDown = false
    private var frameTimestamp: TimeInterval = 0
    private var lastReportTime: TimeInterval = 0

    public init() {}

    public mutating func append(_ report: TouchpadReport, at timestamp: TimeInterval) -> TouchpadFrame? {
        var completed: TouchpadFrame?

        if let current = scanTime,
           current != report.scanTime || contacts[report.contactID] != nil {
            completed = makeFrame()
            scanTime = nil
            contacts.removeAll(keepingCapacity: true)
            pointerDown = false
        }

        if scanTime == nil {
            scanTime = report.scanTime
        }
        frameTimestamp = timestamp
        lastReportTime = timestamp
        pointerDown = pointerDown || report.pointer
        if report.tip {
            contacts[report.contactID] = TouchContact(id: report.contactID, x: report.x, y: report.y)
        } else {
            contacts.removeValue(forKey: report.contactID)
        }
        return completed
    }

    public mutating func flushIfIdle(
        at now: TimeInterval,
        timeout: TimeInterval = 0.028
    ) -> TouchpadFrame? {
        guard scanTime != nil, now - lastReportTime >= timeout else { return nil }
        let frame = makeFrame()
        reset()
        return frame
    }

    public mutating func flush() -> TouchpadFrame? {
        guard scanTime != nil else { return nil }
        let frame = makeFrame()
        reset()
        return frame
    }

    public mutating func reset() {
        scanTime = nil
        contacts.removeAll(keepingCapacity: true)
        pointerDown = false
        frameTimestamp = 0
        lastReportTime = 0
    }

    private func makeFrame() -> TouchpadFrame? {
        guard let scanTime else { return nil }
        return TouchpadFrame(
            scanTime: scanTime,
            timestamp: frameTimestamp,
            contacts: contacts.values.sorted { $0.id < $1.id },
            pointerDown: pointerDown
        )
    }
}

public struct MultiTouchGestureConfiguration: Equatable, Sendable {
    public var threeFingerGesturesEnabled: Bool
    public var fourFingerGesturesEnabled: Bool
    /// Finger count must stay unchanged for this long before motion is measured.
    public var settleTime: TimeInterval
    /// Normalized centroid movement (by trackpad width/height) that starts a swipe.
    public var beginSwipeThreshold: Double
    /// The dominant axis must be this many times larger than the other axis.
    public var beginAxisRatio: Double
    /// Relative RMS spread change that starts a four-finger pinch.
    public var beginPinchThreshold: Double
    /// A pinch must be this many times larger than centroid translation.
    public var pinchDominanceRatio: Double
    /// Gesture progress at the maximum normalized travel span.
    public var horizontalProgressSpan: Double
    public var verticalProgressSpan: Double
    public var pinchProgressSpan: Double
    /// Suppress changed events for progress changes smaller than this.
    public var progressEpsilon: Double
    public var maxProgress: Double
    /// Lifting below this progress cancels instead of ending the gesture.
    public var cancelProgressThreshold: Double
    public var minimumPinchSpread: Double
    public var trackpadWidth: Double
    public var trackpadHeight: Double

    public init(
        threeFingerGesturesEnabled: Bool = true,
        fourFingerGesturesEnabled: Bool = true,
        settleTime: TimeInterval = 0.055,
        beginSwipeThreshold: Double = 0.025,
        beginAxisRatio: Double = 1.20,
        beginPinchThreshold: Double = 0.12,
        pinchDominanceRatio: Double = 1.80,
        horizontalProgressSpan: Double = 0.26,
        verticalProgressSpan: Double = 0.22,
        pinchProgressSpan: Double = 0.30,
        progressEpsilon: Double = 0.008,
        maxProgress: Double = 2.0,
        cancelProgressThreshold: Double = 0.04,
        minimumPinchSpread: Double = 120,
        trackpadWidth: Double = 2751,
        trackpadHeight: Double = 1771
    ) {
        self.threeFingerGesturesEnabled = threeFingerGesturesEnabled
        self.fourFingerGesturesEnabled = fourFingerGesturesEnabled
        self.settleTime = settleTime
        self.beginSwipeThreshold = beginSwipeThreshold
        self.beginAxisRatio = beginAxisRatio
        self.beginPinchThreshold = beginPinchThreshold
        self.pinchDominanceRatio = pinchDominanceRatio
        self.horizontalProgressSpan = horizontalProgressSpan
        self.verticalProgressSpan = verticalProgressSpan
        self.pinchProgressSpan = pinchProgressSpan
        self.progressEpsilon = progressEpsilon
        self.maxProgress = maxProgress
        self.cancelProgressThreshold = cancelProgressThreshold
        self.minimumPinchSpread = minimumPinchSpread
        self.trackpadWidth = trackpadWidth
        self.trackpadHeight = trackpadHeight
    }
}

/// Turns complete multi-finger touchpad frames into a live stream of system
/// gesture updates: began → changed… → ended/cancelled. Pointer and scroll
/// handling for one/two fingers stays in `TouchpadEngine`.
public struct MultiTouchGestureEngine {
    public var configuration: MultiTouchGestureConfiguration

    private struct Candidate {
        var ids: Set<UInt8>
        var baseline: [UInt8: (x: Double, y: Double)]
        var settleUntil: TimeInterval
        var armed: Bool
    }

    private struct ActiveGesture {
        let kind: SystemGestureKind
        var baseline: [UInt8: (x: Double, y: Double)]
        var trackedIDs: Set<UInt8>
        var lastSentProgress: Double
    }

    private var candidate: Candidate?
    private var active: ActiveGesture?
    private var suppressUntilBelowThree = false

    public init(configuration: MultiTouchGestureConfiguration = MultiTouchGestureConfiguration()) {
        self.configuration = configuration
    }

    /// Cancels any live gesture and clears all state.
    public mutating func reset(at timestamp: TimeInterval) -> [SystemGestureUpdate] {
        let updates = finishActive(at: timestamp, forceCancel: true)
        candidate = nil
        suppressUntilBelowThree = false
        return updates
    }

    /// Explicitly cancels a live gesture (for example when touchpad is turned off).
    public mutating func cancelActive(at timestamp: TimeInterval) -> [SystemGestureUpdate] {
        let updates = finishActive(at: timestamp, forceCancel: true)
        candidate = nil
        return updates
    }

    public mutating func process(_ frame: TouchpadFrame) -> [SystemGestureUpdate] {
        let now = frame.timestamp
        let positions = Dictionary(uniqueKeysWithValues: frame.contacts.map { ($0.id, ($0.x, $0.y)) })
        let ids = Set(positions.keys)
        let count = ids.count

        if count < 3 {
            var updates: [SystemGestureUpdate] = []
            if active != nil {
                updates = finishActive(at: now, forceCancel: false)
            }
            candidate = nil
            suppressUntilBelowThree = false
            return updates
        }

        if suppressUntilBelowThree {
            return []
        }

        if let current = active {
            var gesture = current
            let remaining = gesture.trackedIDs.intersection(ids)
            if remaining.count < 2 {
                return finishActive(at: now, forceCancel: false)
            }
            if remaining != gesture.trackedIDs {
                gesture.trackedIDs = remaining
                gesture.baseline = gesture.baseline.filter { remaining.contains($0.key) }
                active = gesture
            }

            let progress = progress(
                for: gesture.kind,
                baseline: gesture.baseline,
                positions: positions,
                ids: Array(remaining)
            )
            let clamped = min(max(progress, 0), configuration.maxProgress)
            if abs(clamped - gesture.lastSentProgress) >= configuration.progressEpsilon {
                gesture.lastSentProgress = clamped
                active = gesture
                return [SystemGestureUpdate(kind: gesture.kind, phase: .changed, progress: clamped, timestamp: now)]
            }
            return []
        }

        guard var current = candidate else {
            candidate = Candidate(
                ids: ids,
                baseline: positions,
                settleUntil: now + configuration.settleTime,
                armed: false
            )
            return []
        }

        if ids != current.ids {
            // Finger count or contact IDs changed while waiting to start:
            // re-arm a full settle window for the new finger set.
            candidate = Candidate(
                ids: ids,
                baseline: positions,
                settleUntil: now + configuration.settleTime,
                armed: false
            )
            return []
        }

        if !current.armed {
            current.baseline = positions
            if now >= current.settleUntil {
                current.armed = true
            }
            candidate = current
            return []
        }

        guard let kind = beginKind(ids: Array(ids), baseline: current.baseline, positions: positions) else {
            return []
        }

        let startProgress = min(
            max(progress(for: kind, baseline: current.baseline, positions: positions, ids: Array(ids)), 0),
            configuration.maxProgress
        )
        active = ActiveGesture(
            kind: kind,
            baseline: current.baseline,
            trackedIDs: ids,
            lastSentProgress: startProgress
        )
        candidate = nil
        return [SystemGestureUpdate(kind: kind, phase: .began, progress: startProgress, timestamp: now)]
    }

    private mutating func finishActive(
        at timestamp: TimeInterval,
        forceCancel: Bool
    ) -> [SystemGestureUpdate] {
        guard let gesture = active else { return [] }
        active = nil
        suppressUntilBelowThree = true
        let phase: SystemGesturePhase = forceCancel
            || gesture.lastSentProgress <= configuration.cancelProgressThreshold ? .cancelled : .ended
        return [SystemGestureUpdate(
            kind: gesture.kind,
            phase: phase,
            progress: gesture.lastSentProgress,
            timestamp: timestamp
        )]
    }

    private func beginKind(
        ids: [UInt8],
        baseline: [UInt8: (x: Double, y: Double)],
        positions: [UInt8: (x: Double, y: Double)]
    ) -> SystemGestureKind? {
        let fingers = ids.count
        let enabled: Bool
        switch fingers {
        case 3:
            enabled = configuration.threeFingerGesturesEnabled
        case 4:
            enabled = configuration.fourFingerGesturesEnabled
        default:
            enabled = false
        }
        guard enabled else { return nil }

        let (dx, dy) = centroidDelta(ids: ids, baseline: baseline, positions: positions)
        let nx = dx / max(configuration.trackpadWidth, 1)
        let ny = dy / max(configuration.trackpadHeight, 1)
        let translation = hypot(nx, ny)

        if fingers == 4 {
            let startSpread = spread(baseline, ids)
            let currentSpread = spread(positions, ids)
            if startSpread >= configuration.minimumPinchSpread {
                let relative = (currentSpread - startSpread) / startSpread
                if abs(relative) >= configuration.beginPinchThreshold,
                   abs(relative) >= translation * configuration.pinchDominanceRatio {
                    return .pinch(direction: relative < 0 ? .inward : .outward, fingers: 4)
                }
            }
        }

        let ax = abs(nx)
        let ay = abs(ny)
        let dominant = max(ax, ay)
        let secondary = min(ax, ay)
        guard dominant >= configuration.beginSwipeThreshold,
              dominant >= secondary * configuration.beginAxisRatio else {
            return nil
        }
        if ax >= ay {
            return .swipe(axis: .horizontal, direction: dx < 0 ? .left : .right, fingers: fingers)
        }
        return .swipe(axis: .vertical, direction: dy < 0 ? .up : .down, fingers: fingers)
    }

    private func progress(
        for kind: SystemGestureKind,
        baseline: [UInt8: (x: Double, y: Double)],
        positions: [UInt8: (x: Double, y: Double)],
        ids: [UInt8]
    ) -> Double {
        guard ids.count >= 2 else { return 0 }
        switch kind {
        case .swipe(let axis, let direction, _):
            let (dx, dy) = centroidDelta(ids: ids, baseline: baseline, positions: positions)
            let nx = dx / max(configuration.trackpadWidth, 1)
            let ny = dy / max(configuration.trackpadHeight, 1)
            let forward: Double
            let span: Double
            switch (axis, direction) {
            case (.horizontal, .right):
                forward = nx
                span = configuration.horizontalProgressSpan
            case (.horizontal, .left):
                forward = -nx
                span = configuration.horizontalProgressSpan
            case (.vertical, .up):
                forward = -ny
                span = configuration.verticalProgressSpan
            default:
                forward = ny
                span = configuration.verticalProgressSpan
            }
            return max(0, forward) / max(span, 0.0001)

        case .pinch(let direction, _):
            let startSpread = spread(baseline, ids)
            guard startSpread > 0 else { return 0 }
            let currentSpread = spread(positions, ids)
            let relative = (currentSpread - startSpread) / startSpread
            let forward = direction == .outward ? relative : -relative
            return max(0, forward) / max(configuration.pinchProgressSpan, 0.0001)
        }
    }

    private func centroidDelta(
        ids: [UInt8],
        baseline: [UInt8: (x: Double, y: Double)],
        positions: [UInt8: (x: Double, y: Double)]
    ) -> (x: Double, y: Double) {
        var sumX = 0.0
        var sumY = 0.0
        var count = 0
        for id in ids {
            guard let base = baseline[id], let current = positions[id] else { continue }
            sumX += current.x - base.x
            sumY += current.y - base.y
            count += 1
        }
        guard count > 0 else { return (0, 0) }
        return (sumX / Double(count), sumY / Double(count))
    }

    private func spread(
        _ points: [UInt8: (x: Double, y: Double)],
        _ ids: [UInt8]
    ) -> Double {
        let values = ids.compactMap { points[$0] }
        guard !values.isEmpty else { return 0 }
        let n = Double(values.count)
        let cx = values.reduce(0) { $0 + $1.x } / n
        let cy = values.reduce(0) { $0 + $1.y } / n
        let sum = values.reduce(0) { partial, point in
            let dx = point.x - cx
            let dy = point.y - cy
            return partial + dx * dx + dy * dy
        }
        return sqrt(sum / n)
    }
}
