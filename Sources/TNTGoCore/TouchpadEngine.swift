// SPDX-License-Identifier: GPL-3.0-only
import Foundation

public struct TouchpadConfiguration: Equatable, Sendable {
    public var tapToClick: Bool
    public var twoFingerTapRightClick: Bool
    public var scrollEnabled: Bool
    public var tapMaxDuration: TimeInterval
    public var tapMaxTravel: Double
    public var scrollTapSlop: Double
    public var twoFingerSettle: TimeInterval
    public var contactTimeout: TimeInterval
    public var tapEvaluationDelay: TimeInterval
    public var scrollToMoveGrace: TimeInterval
    /// Largest plausible single-report jump. Larger deltas are treated as a
    /// contact-slot reassignment or a lost report, never as pointer motion.
    public var maximumJump: Double

    public init(
        tapToClick: Bool = true,
        twoFingerTapRightClick: Bool = true,
        scrollEnabled: Bool = true,
        tapMaxDuration: TimeInterval = 0.25,
        tapMaxTravel: Double = 28,
        scrollTapSlop: Double = 24,
        twoFingerSettle: TimeInterval = 0.045,
        contactTimeout: TimeInterval = 0.10,
        tapEvaluationDelay: TimeInterval = 0.05,
        scrollToMoveGrace: TimeInterval = 0.12,
        maximumJump: Double = 500
    ) {
        self.tapToClick = tapToClick
        self.twoFingerTapRightClick = twoFingerTapRightClick
        self.scrollEnabled = scrollEnabled
        self.tapMaxDuration = tapMaxDuration
        self.tapMaxTravel = tapMaxTravel
        self.scrollTapSlop = scrollTapSlop
        self.twoFingerSettle = twoFingerSettle
        self.contactTimeout = contactTimeout
        self.tapEvaluationDelay = tapEvaluationDelay
        self.scrollToMoveGrace = scrollToMoveGrace
        self.maximumJump = maximumJump
    }
}

public enum TouchpadButton: Equatable, Sendable {
    case left
    case right
}

public enum TouchpadEvent: Equatable, Sendable {
    /// Raw one-finger movement in touchpad units. The app applies speed and
    /// acceleration before turning this into a pointer event.
    case move(dx: Double, dy: Double, timestamp: TimeInterval)
    /// Raw two-finger centroid movement in touchpad units.
    case scroll(dx: Double, dy: Double, timestamp: TimeInterval)
    case buttonDown(TouchpadButton, timestamp: TimeInterval)
    case buttonUp(TouchpadButton, timestamp: TimeInterval)
    /// A completed tap, already classified as left or right.
    case click(TouchpadButton, count: Int, timestamp: TimeInterval)
}

/// State machine that turns report-2 samples from the TNT Go touchpad into
/// pointer, click, drag and scroll intents.
///
/// The device sends one contact per report (serial protocol). Contact count in
/// the report is intentionally ignored: it is unreliable while the physical
/// button is held. Instead the engine keeps a live contact table and retires
/// contacts that stop reporting for longer than `contactTimeout`.
public struct TouchpadEngine {
    public var configuration: TouchpadConfiguration

    private struct Contact {
        var x: Double
        var y: Double
        var startX: Double
        var startY: Double
        var start: TimeInterval
        var lastTime: TimeInterval
        var travel: Double
        var sawButton: Bool
    }

    private struct TapRecord {
        var start: TimeInterval
        var end: TimeInterval
        var travel: Double
        var sawButton: Bool
    }

    private struct TapSession {
        var records: [TapRecord]
        var maxFingers: Int
        var scrollTravel: Double
        var buttonUsed: Bool
        /// Set once all fingers have left. Tap evaluation waits until this
        /// instant so both fingers of a two-finger tap can be collected.
        var deadline: TimeInterval?
    }

    private var contacts: [UInt8: Contact] = [:]
    private var activeCount = 0
    private var lastContactIDs: Set<UInt8> = []
    private var currentSession: TapSession?
    private var moveReference: (x: Double, y: Double)?
    private var scrollReference: (x: Double, y: Double)?
    private var twoFingerSince: TimeInterval?
    private var suppressOneUntil: TimeInterval = 0
    private var buttonDown = false
    private var leftButtonDown = false

    public init(configuration: TouchpadConfiguration = TouchpadConfiguration()) {
        self.configuration = configuration
    }

    // MARK: - Public entry points

    public mutating func process(
        _ report: TouchpadReport,
        at now: TimeInterval
    ) -> [TouchpadEvent] {
        var events: [TouchpadEvent] = []

        expireStaleContacts(at: now)
        if report.tip {
            insertOrUpdate(report, at: now)
        } else if let contact = contacts.removeValue(forKey: report.contactID) {
            finishContact(contact, endedAt: now)
        }
        syncActivity(at: now, events: &events)
        handlePhysicalButton(report.pointer, at: now, events: &events)
        emitMotion(at: now, events: &events)

        return events
    }

    /// Must be called periodically by the app so taps are delivered even when
    /// the touchpad sends no further reports, and so vanished contacts expire.
    public mutating func tick(at now: TimeInterval) -> [TouchpadEvent] {
        var events: [TouchpadEvent] = []
        expireStaleContacts(at: now)
        syncActivity(at: now, events: &events)
        flushPendingTap(at: now, events: &events)
        return events
    }

    /// Clears all gesture state and releases any held left button.
    public mutating func reset(at now: TimeInterval) -> [TouchpadEvent] {
        var events: [TouchpadEvent] = []
        if leftButtonDown {
            leftButtonDown = false
            events.append(.buttonUp(.left, timestamp: now))
        }
        contacts.removeAll()
        activeCount = 0
        lastContactIDs.removeAll()
        currentSession = nil
        moveReference = nil
        scrollReference = nil
        twoFingerSince = nil
        suppressOneUntil = 0
        buttonDown = false
        return events
    }

    // MARK: - Contact table

    private mutating func expireStaleContacts(at now: TimeInterval) {
        let staleIDs = contacts.compactMap { id, contact -> UInt8? in
            now - contact.lastTime > configuration.contactTimeout ? id : nil
        }
        for id in staleIDs {
            guard let contact = contacts.removeValue(forKey: id) else { continue }
            let end = min(now, contact.lastTime + configuration.contactTimeout)
            finishContact(contact, endedAt: end)
        }
    }

    private mutating func insertOrUpdate(_ report: TouchpadReport, at now: TimeInterval) {
        if var contact = contacts[report.contactID] {
            let distance = hypot(report.x - contact.x, report.y - contact.y)
            if distance <= configuration.maximumJump {
                contact.travel += distance
            }
            contact.x = report.x
            contact.y = report.y
            contact.lastTime = now
            if buttonDown {
                contact.sawButton = true
            }
            contacts[report.contactID] = contact
        } else {
            contacts[report.contactID] = Contact(
                x: report.x,
                y: report.y,
                startX: report.x,
                startY: report.y,
                start: now,
                lastTime: now,
                travel: 0,
                sawButton: buttonDown
            )
        }
    }

    private mutating func finishContact(_ contact: Contact, endedAt: TimeInterval) {
        if currentSession == nil {
            // This is only reachable if a contact existed outside a session
            // (for example after an external reset); keep the record safe.
            currentSession = TapSession(
                records: [],
                maxFingers: activeCount,
                scrollTravel: 0,
                buttonUsed: buttonDown,
                deadline: nil
            )
        }
        currentSession?.records.append(TapRecord(
            start: contact.start,
            end: endedAt,
            travel: contact.travel,
            sawButton: contact.sawButton || buttonDown
        ))
    }

    // MARK: - Mode and tap-session transitions

    private mutating func syncActivity(at now: TimeInterval, events: inout [TouchpadEvent]) {
        let newIDs = Set(contacts.keys)
        let newCount = newIDs.count
        let oldCount = activeCount
        let oldIDs = lastContactIDs

        if oldCount == 0, newCount > 0 {
            // A fresh touch starts a fresh tap session. Any completed previous
            // tap is delivered immediately, even if its grouping delay has not
            // elapsed yet. Waiting for the deadline here would let the new
            // contact join the old session and lose the second click of a fast
            // double-tap.
            if let pending = currentSession, pending.deadline != nil {
                currentSession = nil
                evaluate(pending, at: now, events: &events)
            }
            if currentSession == nil {
                currentSession = TapSession(
                    records: [],
                    maxFingers: newCount,
                    scrollTravel: 0,
                    buttonUsed: buttonDown,
                    deadline: nil
                )
            }
            suppressOneUntil = 0
        }

        if oldCount > 0, newCount == 0, var session = currentSession {
            if session.deadline == nil {
                session.deadline = now + configuration.tapEvaluationDelay
                currentSession = session
            }
        }

        if var session = currentSession, newCount > session.maxFingers {
            session.maxFingers = newCount
            currentSession = session
        }

        if newIDs != oldIDs {
            moveReference = nil
            scrollReference = nil

            if newCount >= 2, oldIDs.count < 2 || !newIDs.isSuperset(of: oldIDs) {
                twoFingerSince = now
            }
            if newCount == 1, oldIDs.count >= 2 {
                // Residual finger after scrolling: do not let the centroid jump
                // become pointer movement for a short grace period.
                suppressOneUntil = now + configuration.scrollToMoveGrace
            }
            if newCount == 0 {
                twoFingerSince = nil
                suppressOneUntil = 0
            }
            lastContactIDs = newIDs
        }

        activeCount = newCount
    }

    private mutating func handlePhysicalButton(
        _ pressed: Bool,
        at now: TimeInterval,
        events: inout [TouchpadEvent]
    ) {
        guard pressed != buttonDown else { return }
        buttonDown = pressed
        currentSession?.buttonUsed = true

        if pressed {
            scrollReference = nil
            for id in contacts.keys {
                contacts[id]?.sawButton = true
            }
            if contacts.count >= 2 {
                // Two fingers down while clicking acts as a right click.
                events.append(.buttonDown(.right, timestamp: now))
                events.append(.buttonUp(.right, timestamp: now))
            } else {
                leftButtonDown = true
                events.append(.buttonDown(.left, timestamp: now))
            }
        } else {
            if leftButtonDown {
                leftButtonDown = false
                events.append(.buttonUp(.left, timestamp: now))
            }
            // Require two fingers to settle again after a click before scroll.
            twoFingerSince = now
            scrollReference = nil
        }
    }

    // MARK: - Pointer and scroll deltas

    private mutating func emitMotion(at now: TimeInterval, events: inout [TouchpadEvent]) {
        let count = contacts.count

        if count == 2 {
            moveReference = nil
            if buttonDown || !configuration.scrollEnabled {
                scrollReference = nil
                twoFingerSince = now
                return
            }

            if twoFingerSince == nil {
                twoFingerSince = now
            }
            guard let since = twoFingerSince, now - since >= configuration.twoFingerSettle else {
                scrollReference = nil
                return
            }

            let points = contacts.values
            let cx = points.reduce(0) { $0 + $1.x } / 2
            let cy = points.reduce(0) { $0 + $1.y } / 2

            if let reference = scrollReference {
                let dx = cx - reference.x
                let dy = cy - reference.y
                if hypot(dx, dy) <= configuration.maximumJump, abs(dx) + abs(dy) > 0.0001 {
                    events.append(.scroll(dx: dx, dy: dy, timestamp: now))
                    currentSession?.scrollTravel += abs(dx) + abs(dy)
                }
            }
            scrollReference = (cx, cy)
            return
        }

        scrollReference = nil

        if count == 1,
           let contact = contacts.values.first,
           now >= suppressOneUntil,
           leftButtonDown || !buttonDown {
            if let reference = moveReference {
                let dx = contact.x - reference.x
                let dy = contact.y - reference.y
                if hypot(dx, dy) <= configuration.maximumJump, abs(dx) + abs(dy) > 0.0001 {
                    events.append(.move(dx: dx, dy: dy, timestamp: now))
                }
            }
            moveReference = (contact.x, contact.y)
            return
        }

        moveReference = nil
        if count >= 2 {
            twoFingerSince = now
        }
    }

    // MARK: - Tap evaluation

    private mutating func flushPendingTap(
        at now: TimeInterval,
        events: inout [TouchpadEvent]
    ) {
        guard let session = currentSession, let deadline = session.deadline, now >= deadline else {
            return
        }
        currentSession = nil
        evaluate(session, at: now, events: &events)
    }

    private func evaluate(
        _ session: TapSession,
        at now: TimeInterval,
        events: inout [TouchpadEvent]
    ) {
        guard !session.buttonUsed else { return }
        guard session.scrollTravel <= configuration.scrollTapSlop else { return }
        guard session.records.count == session.maxFingers else { return }

        let allValid = session.records.allSatisfy { record in
            !record.sawButton
                && record.end - record.start <= configuration.tapMaxDuration
                && record.travel <= configuration.tapMaxTravel
        }
        guard allValid else { return }

        switch session.maxFingers {
        case 1:
            guard configuration.tapToClick else { return }
            events.append(.click(.left, count: 1, timestamp: now))
        case 2:
            guard configuration.tapToClick, configuration.twoFingerTapRightClick else { return }
            events.append(.click(.right, count: 1, timestamp: now))
        default:
            return
        }
    }
}
