// SPDX-License-Identifier: GPL-3.0-only
//
// Dock swipe payload serialization adapted from InstantSpaceSwitcher
// (https://github.com/jurplel/InstantSpaceSwitcher), Sources/ISS/event_serialize.c,
// Copyright (c) 2026 jurplel, licensed under the MIT License.
// Swift translation and TNT Go Bridge integration by its contributors, 2026.
// The MIT license text is in LICENSES/InstantSpaceSwitcher-MIT.txt.

import CoreGraphics
import Foundation
import TNTGoCore

/// Sends live system gesture updates to macOS as Dock swipe events, so that
/// WindowServer, WindowManager and Dock animate/follow the gesture natively as
/// the fingers move. No keyboard shortcuts and no virtual HID device are used.
///
/// The macOS 27 event layout and serialized IOHID payload follow
/// InstantSpaceSwitcher's event serialization (MIT License).
final class SystemGesturePoster {
    enum DockSwipeMotion: Int64 {
        case horizontal = 1
        case vertical = 2
        case pinch = 3
    }

    private struct ActiveGesture {
        let motion: DockSwipeMotion
        let sign: Double
        var progress: Double
    }

    private var active: ActiveGesture?
    private var loggedNoAccess = false

    /// Sends one update immediately. Called from the HID callback on the main
    /// run loop so event timing follows the 140 Hz touchpad frame stream.
    func perform(_ update: SystemGestureUpdate) {
        guard CGPreflightPostEventAccess() else {
            active = nil
            if !loggedNoAccess {
                loggedNoAccess = true
                DriverLog.shared.error("system gesture skipped: Accessibility not granted")
            }
            return
        }
        loggedNoAccess = false

        switch update.phase {
        case .began:
            if active != nil {
                endActive(cancelled: true, timestamp: update.timestamp)
            }
            let mapping = mapping(for: update.kind)
            let progress = max(update.progress, 0)
            active = ActiveGesture(motion: mapping.motion, sign: mapping.sign, progress: progress)
            post(motion: mapping.motion, phase: 1, progress: mapping.sign * progress)

        case .changed:
            guard var current = active else { return }
            current.progress = max(update.progress, 0)
            active = current
            post(motion: current.motion, phase: 2, progress: current.sign * current.progress)

        case .ended:
            guard let current = active else { return }
            active = nil
            post(motion: current.motion, phase: 4, progress: current.sign * current.progress)

        case .cancelled:
            guard let current = active else { return }
            active = nil
            post(motion: current.motion, phase: 8, progress: current.sign * current.progress)
        }
    }

    /// Safety net for disable, disconnect and quit. Never leaves an indirect
    /// gesture open in WindowServer.
    func cancelActive(at timestamp: TimeInterval) {
        endActive(cancelled: true, timestamp: timestamp)
    }

    private func endActive(cancelled: Bool, timestamp: TimeInterval) {
        guard let current = active else { return }
        active = nil
        post(motion: current.motion, phase: cancelled ? 8 : 4, progress: current.sign * current.progress)
    }

    private func mapping(for kind: SystemGestureKind) -> (motion: DockSwipeMotion, sign: Double) {
        let natural = Self.naturalScrollingEnabled()
        switch kind {
        case .swipe(let axis, let direction, _):
            let motion: DockSwipeMotion = axis == .horizontal ? .horizontal : .vertical
            // Verified on macOS 27.3.1 with natural scrolling on:
            // horizontal left = -1 / right = +1, vertical up = +1 / down = -1.
            let fingerSign: Double
            switch direction {
            case .left: fingerSign = -1
            case .right: fingerSign = 1
            case .up: fingerSign = 1
            case .down: fingerSign = -1
            }
            return (motion, fingerSign * (natural ? 1 : -1))

        case .pinch(let direction, _):
            // Verified on macOS 27.3.1: outward (+1) shows the desktop,
            // inward (-1) opens the system application launcher.
            return (.pinch, direction == .outward ? 1 : -1)
        }
    }

    static func naturalScrollingEnabled() -> Bool {
        (UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool) ?? true
    }

    // MARK: - CGEvent + serialized IOHIDEvent payload

    private func post(motion: DockSwipeMotion, phase: Int64, progress: Double) {
        guard let event = CGEvent(source: nil) else { return }
        setInt(event, 55, 30)                    // kCGSEventDockControl
        setInt(event, 110, 23)                   // kIOHIDEventTypeDockSwipe
        setInt(event, 132, phase)                // kCGEventGesturePhase
        setInt(event, 134, phase)                // phase alias
        setInt(event, 123, Int64(motion.rawValue)) // swipe motion / axis
        setInt(event, 115, 0)                    // swipe mask
        setDouble(event, 124, progress)          // swipe progress
        setDouble(event, 125, 0.1)               // position x
        setDouble(event, 138, 3.0)               // zoom delta y
        setDouble(event, 169, Double(mach_absolute_time()))

        guard let augmented = Self.augmentDockSwipe(
            event,
            motion: Int64(motion.rawValue),
            progress: progress,
            phase: phase,
            velocityX: 0,
            velocityY: 0
        ) else {
            DriverLog.shared.error("could not serialize macOS 27 dock swipe payload")
            return
        }

        let companion = CGEvent(source: nil)
        if let companion {
            setInt(companion, 55, 29)           // kCGSEventGesture
        }
        augmented.post(tap: .cgSessionEventTap)
        companion?.post(tap: .cgSessionEventTap)
    }

    private static func augmentDockSwipe(
        _ event: CGEvent,
        motion: Int64,
        progress: Double,
        phase: Int64,
        velocityX: Double,
        velocityY: Double
    ) -> CGEvent? {
        guard let raw = event.data else { return nil }
        let original = raw as Data
        guard original.count >= 4,
              original[0] == 0, original[1] == 0, original[2] == 0, original[3] == 2 else {
            return nil
        }

        let includeVelocity = velocityX != 0 || velocityY != 0 || phase == 4
        var payload = Data()

        // IOHIDSystemQueueElementHeader
        let timestamp = event.timestamp == 0 ? mach_absolute_time() : event.timestamp
        appendLE(timestamp, to: &payload)
        appendLE(UInt64(0), to: &payload)       // sender id
        appendLE(UInt32(0), to: &payload)       // options
        appendLE(UInt32(0), to: &payload)       // attribute length
        appendLE(UInt32(includeVelocity ? 2 : 1), to: &payload)

        // IOHIDFluidTouchGestureData (40 bytes)
        appendLE(UInt32(40), to: &payload)
        appendLE(UInt32(23), to: &payload)      // kIOHIDEventTypeDockSwipe
        appendLE(UInt32((UInt32(phase) & 0xff) << 24), to: &payload)
        appendLE(UInt8(0), to: &payload)        // depth
        payload.append(contentsOf: [0, 0, 0])   // reserved
        appendLE(fixed1616(0.1), to: &payload)  // position x
        appendLE(fixed1616(0.1), to: &payload)  // position y
        appendLE(Int32(0), to: &payload)        // position z
        appendLE(UInt32(0), to: &payload)       // swipe mask
        appendLE(UInt16(truncatingIfNeeded: motion), to: &payload)
        appendLE(UInt16(3), to: &payload)       // kIOHIDGestureFlavorDockPrimary
        appendLE(fixed1616(progress), to: &payload)

        if includeVelocity {
            appendLE(UInt32(28), to: &payload)
            appendLE(UInt32(9), to: &payload)   // kIOHIDEventTypeVelocity
            appendLE(UInt32(0), to: &payload)
            appendLE(UInt8(1), to: &payload)    // depth
            payload.append(contentsOf: [0, 0, 0])
            appendLE(fixed1616(velocityX), to: &payload)
            appendLE(fixed1616(velocityY), to: &payload)
            appendLE(Int32(0), to: &payload)
        }

        // 4-byte tag: 16-bit payload size, then field 4205, both big-endian.
        let payloadLength = UInt16(clamping: payload.count)
        var finalData = original
        finalData.append(UInt8((payloadLength >> 8) & 0xff))
        finalData.append(UInt8(payloadLength & 0xff))
        finalData.append(UInt8((4205 >> 8) & 0xff))
        finalData.append(UInt8(4205 & 0xff))
        finalData.append(payload)

        return CGEvent(withDataAllocator: nil, data: finalData as CFData)
    }

    private static func fixed1616(_ value: Double) -> Int32 {
        if !value.isFinite { return 0 }
        let scaled = value * 65536.0
        if scaled >= Double(Int32.max) { return Int32.max }
        if scaled <= Double(Int32.min) { return Int32.min }
        let result = Int32(scaled)
        if result == 0 && value != 0 { return value > 0 ? 1 : -1 }
        return result
    }

    private static func appendLE(_ value: UInt8, to data: inout Data) {
        data.append(value)
    }

    private static func appendLE(_ value: UInt16, to data: inout Data) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
    }

    private static func appendLE(_ value: Int32, to data: inout Data) {
        appendLE(UInt32(bitPattern: value), to: &data)
    }

    private static func appendLE(_ value: UInt32, to data: inout Data) {
        data.append(UInt8(value & 0xff))
        data.append(UInt8((value >> 8) & 0xff))
        data.append(UInt8((value >> 16) & 0xff))
        data.append(UInt8((value >> 24) & 0xff))
    }

    private static func appendLE(_ value: UInt64, to data: inout Data) {
        for shift in stride(from: 0, through: 56, by: 8) {
            data.append(UInt8((value >> UInt64(shift)) & 0xff))
        }
    }

    private func setInt(_ event: CGEvent, _ field: UInt32, _ value: Int64) {
        if let f = CGEventField(rawValue: field) {
            event.setIntegerValueField(f, value: value)
        }
    }

    private func setDouble(_ event: CGEvent, _ field: UInt32, _ value: Double) {
        if let f = CGEventField(rawValue: field) {
            event.setDoubleValueField(f, value: value)
        }
    }
}
