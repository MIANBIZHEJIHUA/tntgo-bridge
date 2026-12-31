// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import CoreGraphics
import Foundation
import TNTGoCore

private func cgFlags(for modifiers: KeyModifiers) -> CGEventFlags {
    var flags: CGEventFlags = []
    if modifiers.contains(.control) { flags.insert(.maskControl) }
    if modifiers.contains(.option) { flags.insert(.maskAlternate) }
    if modifiers.contains(.shift) { flags.insert(.maskShift) }
    if modifiers.contains(.command) { flags.insert(.maskCommand) }
    return flags
}

/// Sends the user's chosen replacement key to macOS as a synthetic key event.
final class KeyEventPoster {
    private let source = CGEventSource(stateID: .combinedSessionState)

    @discardableResult
    func keyDown(_ chord: KeyChord, isRepeat: Bool) -> Bool {
        post(chord, down: true, isRepeat: isRepeat)
    }

    @discardableResult
    func keyUp(_ chord: KeyChord) -> Bool {
        post(chord, down: false, isRepeat: false)
    }

    private func post(_ chord: KeyChord, down: Bool, isRepeat: Bool) -> Bool {
        guard let event = CGEvent(
            keyboardEventSource: source,
            virtualKey: CGKeyCode(chord.keyCode),
            keyDown: down
        ) else { return false }
        event.flags = cgFlags(for: chord.modifiers)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: (isRepeat && down) ? 1 : 0)
        event.post(tap: .cghidEventTap)
        return true
    }
}

/// Owns the physical mouse-button state so movement, drags, clicks and scrolls
/// are posted with a consistent cursor position and button state.
final class PointerEventPoster {
    private let source = CGEventSource(stateID: .combinedSessionState)
    private(set) var leftButtonDown = false
    private(set) var rightButtonDown = false

    private var boundsCache: (rect: CGRect, at: TimeInterval)?
    private var lastClickButton: CGMouseButton?
    private var lastClickTime: TimeInterval = 0
    private var lastClickLocation: CGPoint = .zero
    private var clickCount = 0

    func move(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite, abs(dx) + abs(dy) > 0.0001 else { return }
        var point = cursorLocation()
        point.x += dx
        point.y += dy
        point = clamp(point)

        let type: CGEventType = leftButtonDown ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else { return }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx.rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy.rounded()))
        event.post(tap: .cghidEventTap)
    }

    func buttonDown(_ button: TouchpadButton) {
        switch button {
        case .left:
            guard !leftButtonDown else { return }
            leftButtonDown = true
            resetClickTracking()
            postButton(.left, down: true, clickState: 1)
        case .right:
            guard !rightButtonDown else { return }
            rightButtonDown = true
            resetClickTracking()
            postButton(.right, down: true, clickState: 1)
        }
    }

    func buttonUp(_ button: TouchpadButton) {
        switch button {
        case .left:
            guard leftButtonDown else { return }
            leftButtonDown = false
            postButton(.left, down: false, clickState: 1)
        case .right:
            guard rightButtonDown else { return }
            rightButtonDown = false
            postButton(.right, down: false, clickState: 1)
        }
    }

    /// A completed tap click (or physical two-finger right click).
    func click(_ button: TouchpadButton, count: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        let location = cursorLocation()
        let cgButton: CGMouseButton = button == .left ? .left : .right

        if button == .left,
           lastClickButton == cgButton,
           now - lastClickTime <= NSEvent.doubleClickInterval,
           hypot(location.x - lastClickLocation.x, location.y - lastClickLocation.y) <= 6 {
            clickCount = min(clickCount + 1, 3)
        } else {
            clickCount = 1
        }
        lastClickButton = cgButton
        lastClickTime = now
        lastClickLocation = location

        // A tap classified by the engine is one physical tap. Multi-tap clicks
        // are recognised when repeated taps arrive inside the system interval.
        let state = max(1, min(count, 3))
        postButton(button, down: true, clickState: state == 1 ? clickCount : state)
        postButton(button, down: false, clickState: state == 1 ? clickCount : state)
    }

    func scroll(pixelX: Int32, pixelY: Int32) {
        guard pixelX != 0 || pixelY != 0,
              let event = CGEvent(
                scrollWheelEvent2Source: source,
                units: .pixel,
                wheelCount: 2,
                wheel1: pixelY,
                wheel2: pixelX,
                wheel3: 0
              ) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.post(tap: .cghidEventTap)
    }

    /// Called on disable, disconnect and termination. Guarantees a held mouse
    /// button can never stay stuck down.
    func releaseAll() {
        if rightButtonDown {
            rightButtonDown = false
            postButton(.right, down: false, clickState: 1)
        }
        if leftButtonDown {
            leftButtonDown = false
            postButton(.left, down: false, clickState: 1)
        }
    }

    func resetClickTracking() {
        lastClickButton = nil
        lastClickTime = 0
        clickCount = 0
    }

    private func postButton(_ button: TouchpadButton, down: Bool, clickState: Int) {
        let location = cursorLocation()
        let type: CGEventType
        let cgButton: CGMouseButton
        switch (button, down) {
        case (.left, true): type = .leftMouseDown; cgButton = .left
        case (.left, false): type = .leftMouseUp; cgButton = .left
        case (.right, true): type = .rightMouseDown; cgButton = .right
        case (.right, false): type = .rightMouseUp; cgButton = .right
        }
        guard let event = CGEvent(
            mouseEventSource: source,
            mouseType: type,
            mouseCursorPosition: location,
            mouseButton: cgButton
        ) else { return }
        event.setIntegerValueField(.mouseEventClickState, value: Int64(clickState))
        event.post(tap: .cghidEventTap)
    }

    private func cursorLocation() -> CGPoint {
        CGEvent(source: nil)?.location
            ?? CGEvent(source: source)?.location
            ?? .zero
    }

    private func activeDisplayBounds() -> CGRect {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = boundsCache, now - cached.at < 2 { return cached.rect }
        var count: UInt32 = 0
        var bounds = CGRect.null
        if CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 {
            var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
            if CGGetActiveDisplayList(count, &displays, &count) == .success {
                for display in displays.prefix(Int(count)) {
                    bounds = bounds.union(CGDisplayBounds(display))
                }
            }
        }
        if bounds.isNull || bounds.isEmpty { bounds = CGDisplayBounds(CGMainDisplayID()) }
        boundsCache = (bounds, now)
        return bounds
    }

    private func clamp(_ point: CGPoint) -> CGPoint {
        let bounds = activeDisplayBounds()
        return CGPoint(
            x: min(max(point.x, bounds.minX + 1), bounds.maxX - 1),
            y: min(max(point.y, bounds.minY + 1), bounds.maxY - 1)
        )
    }
}
