// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import TNTGoCore

// MARK: - Touchpad input

extension AppModel {
    func touchpadTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let events = engine.tick(at: now)
        if !events.isEmpty { dispatchTouchEvents(events) }
        if let frame = frameAssembler.flushIfIdle(at: now) {
            handleTouchpadFrame(frame)
        }
    }

    func handleTouchpadFrame(_ frame: TouchpadFrame) {
        guard touchpadEnabled else { return }
        let now = frame.timestamp

        if suppressTouchpadPointer, !dragEngine.isActive,
           frame.contacts.isEmpty || now >= suppressPointerUntil {
            suppressTouchpadPointer = false
        }

        if threeFingerDragEnabled {
            let wasActive = dragEngine.isActive
            let events = dragEngine.process(frame)
            if !events.isEmpty {
                handleThreeFingerDragEvents(events)
            }
            let isActive = dragEngine.isActive
            if isActive {
                if !wasActive {
                    cancelSystemGestureForDrag(at: now)
                }
                suppressSystemGesturesUntilBelowThree = true
                return
            }
            if wasActive, !isActive {
                if frame.contacts.isEmpty {
                    suppressTouchpadPointer = false
                }
                suppressSystemGesturesUntilBelowThree = frame.contacts.count >= 3
                if suppressSystemGesturesUntilBelowThree { return }
            }
            if suppressSystemGesturesUntilBelowThree {
                if frame.contacts.count < 3 {
                    suppressSystemGesturesUntilBelowThree = false
                } else {
                    return
                }
            }
        }

        for update in multiTouchEngine.process(frame) {
            logSystemGestureUpdate(update)
            systemGesturePoster.perform(update)
        }
    }

    func logSystemGestureUpdate(_ update: SystemGestureUpdate) {
        switch update.phase {
        case .began:
            DriverLog.shared.info(
                String(format: "multi-finger gesture began: %@ progress=%.2f", describe(update.kind), update.progress)
            )
        case .ended, .cancelled:
            DriverLog.shared.info(
                String(format: "multi-finger gesture %@: %@ progress=%.2f",
                       update.phase == .ended ? "ended" : "cancelled",
                       describe(update.kind), update.progress)
            )
        case .changed:
            break
        }
    }

    func cancelSystemGestureForDrag(at now: TimeInterval) {
        for update in multiTouchEngine.reset(at: now) {
            DriverLog.shared.info("multi-finger gesture cancelled for three-finger drag: \(describe(update.kind))")
            systemGesturePoster.perform(update)
        }
        systemGesturePoster.cancelActive(at: now)
    }

    func handleThreeFingerDragEvents(_ events: [ThreeFingerDragEvent]) {
        for event in events {
            switch event {
            case .began(let dx, let dy, let timestamp):
                guard touchpadEnabled else { continue }
                dragOwnsLeftButton = !pointerPoster.leftButtonDown
                if dragOwnsLeftButton {
                    pointerPoster.buttonDown(.left)
                }
                suppressTouchpadPointer = true
                DriverLog.shared.info("three-finger drag began")
                postPointerMove(dx: dx, dy: dy, timestamp: timestamp)

            case .moved(let dx, let dy, let timestamp):
                guard touchpadEnabled else { continue }
                postPointerMove(dx: dx, dy: dy, timestamp: timestamp)

            case .ended(let timestamp):
                finishThreeFingerDrag(at: timestamp, reason: "ended")

            case .cancelled(let timestamp):
                finishThreeFingerDrag(at: timestamp, reason: "cancelled")
            }
        }
    }

    func finishThreeFingerDrag(at timestamp: TimeInterval, reason: String) {
        if dragOwnsLeftButton {
            dragOwnsLeftButton = false
            pointerPoster.buttonUp(.left)
        }
        if suppressTouchpadPointer {
            suppressPointerUntil = max(suppressPointerUntil, timestamp + 0.12)
        }
        DriverLog.shared.info("three-finger drag \(reason)")
    }

    func cancelThreeFingerDrag(at now: TimeInterval) {
        let events = dragEngine.reset(at: now)
        if !events.isEmpty {
            handleThreeFingerDragEvents(events)
        }
        dragOwnsLeftButton = false
        suppressTouchpadPointer = false
        suppressPointerUntil = 0
        suppressSystemGesturesUntilBelowThree = false
    }

    func cancelMultiTouchGesture(at now: TimeInterval) {
        let updates = multiTouchEngine.reset(at: now)
        for update in updates {
            DriverLog.shared.info("multi-finger gesture cancelled for reset: \(describe(update.kind))")
            systemGesturePoster.perform(update)
        }
        systemGesturePoster.cancelActive(at: now)
        frameAssembler.reset()
    }

    func describe(_ kind: SystemGestureKind) -> String {
        switch kind {
        case .swipe(let axis, let direction, let fingers):
            return "swipe \(axis) \(direction) fingers=\(fingers)"
        case .pinch(let direction, let fingers):
            return "pinch \(direction) fingers=\(fingers)"
        }
    }

    // MARK: - Touchpad output

    func applyTouchpadConfiguration() {
        engine.configuration.tapToClick = tapToClick
        engine.configuration.scrollEnabled = scrollEnabled
    }

    func resetTouchpadDefaults() {
        pointerSpeed = 1.0
        scrollSpeed = 1.0
        tapToClick = true
        scrollEnabled = true
        reverseScroll = false
        if Self.systemThreeFingerDragEnabled() {
            threeFingerDragEnabled = true
            threeFingerGesturesEnabled = false
        } else {
            threeFingerGesturesEnabled = true
            threeFingerDragEnabled = false
        }
        fourFingerGesturesEnabled = true
        touchpadEnabled = true
    }

    func postPointerMove(dx: Double, dy: Double, timestamp: TimeInterval) {
        let previous = lastMoveTimestamp
        lastMoveTimestamp = timestamp
        let dt = previous > 0 ? max(timestamp - previous, 0.001) : 0.008
        let speed = hypot(dx, dy) / min(max(dt, 0.004), 0.08)
        let dragging = pointerPoster.leftButtonDown
        let boost = dragging ? 1.0 : 1.0 + 0.60 * min(speed / 900.0, 2.0)
        let gain = baseMoveGain * pointerSpeed * boost
        DriverLog.shared.debug(
            String(format: "event move dx=%.1f dy=%.1f speed=%.0f gain=%.2f drag=%@", dx, dy, speed, gain, dragging ? "yes" : "no")
        )
        pointerPoster.move(dx: dx * gain, dy: dy * gain)
    }

    func dispatchTouchEvents(_ events: [TouchpadEvent]) {
        for event in events {
            switch event {
            case .move(let dx, let dy, let timestamp):
                guard touchpadEnabled, !suppressTouchpadPointer else { continue }
                postPointerMove(dx: dx, dy: dy, timestamp: timestamp)

            case .scroll(let dx, let dy, _):
                guard touchpadEnabled, scrollEnabled, !suppressTouchpadPointer else { continue }
                let natural = naturalScrollingEnabled != reverseScroll
                let sign = natural ? 1.0 : -1.0
                let gain = baseScrollGain * scrollSpeed * sign
                scrollResidualX += dx * gain
                scrollResidualY += dy * gain
                let pixelX = Int32(scrollResidualX.rounded())
                let pixelY = Int32(scrollResidualY.rounded())
                guard pixelX != 0 || pixelY != 0 else { continue }
                scrollResidualX -= Double(pixelX)
                scrollResidualY -= Double(pixelY)
                DriverLog.shared.debug("event scroll raw=(\(Int(dx.rounded())),\(Int(dy.rounded()))) pixels=(\(pixelX),\(pixelY))")
                pointerPoster.scroll(pixelX: pixelX, pixelY: pixelY)

            case .buttonDown(let button, _):
                guard touchpadEnabled else { continue }
                DriverLog.shared.info("touchpad physical buttonDown \(button)")
                pointerPoster.buttonDown(button)

            case .buttonUp(let button, _):
                // Always deliver releases, even if touchpad was just disabled.
                DriverLog.shared.info("touchpad physical buttonUp \(button)")
                pointerPoster.buttonUp(button)

            case .click(let button, let count, _):
                guard touchpadEnabled else { continue }
                DriverLog.shared.info("touchpad tap click \(button) count=\(count)")
                pointerPoster.click(button, count: count)
            }
        }
    }
}
