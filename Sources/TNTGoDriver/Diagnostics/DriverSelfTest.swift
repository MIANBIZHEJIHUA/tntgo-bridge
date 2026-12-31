// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import TNTGoCore

/// Hidden end-to-end diagnostic (`--self-test`). It posts the same events the
/// driver posts and observes them through a session event tap, so it verifies
/// the installed app's TCC grants and event pipeline without needing external
/// software. A small test window catches the clicks instead of the desktop.
final class DriverSelfTest {
    private struct Observation {
        let type: CGEventType
        let keyCode: Int64
        let flags: CGEventFlags
        let location: CGPoint
        let clickState: Int64
        let scrollY: Int64
        let scrollX: Int64
        let continuous: Int64
    }

    private var observations: [Observation] = []
    private var passCount = 0
    private var failCount = 0
    private var window: NSWindow?
    private var eventTap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private let resultURL: URL = {
        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/TNTGoDriver", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("selftest.log")
    }()

    func run() -> Int32 {
        try? FileManager.default.removeItem(at: resultURL)
        write(L10n.format("%@ self-test", AppInfo.localizedName))
        write("bundle=\(Bundle.main.bundleIdentifier ?? "nil") version=\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")

        check("Accessibility permission (AXIsProcessTrusted)", AXIsProcessTrusted())
        check("Input Monitoring permission (CGPreflightListenEventAccess)", CGPreflightListenEventAccess())

        guard installEventTap() else {
            write("FATAL: cannot create session event tap (Input Monitoring missing?)")
            return 1
        }

        let originalPointer = CGEvent(source: nil)?.location
        prepareTestWindow()
        pump(0.35)

        // 1. Voice-key chain: HID usage 0xAC -> detector -> mapped F15 key event.
        var detector = VoiceKeyDetector()
        let normal = BootKeyboardReport(modifiers: 0, keyUsages: [0x04])
        let voice = BootKeyboardReport(modifiers: 0, keyUsages: [0x04, 0xAC])
        let keyPoster = KeyEventPoster()
        let down = detector.process(bootReport: voice, at: 1)
        check("Voice key press edge", down?.edge == .down)
        keyPoster.keyDown(.f15, isRepeat: false)
        pump(0.08)
        let up = detector.process(bootReport: normal, at: 2)
        check("Voice key release edge", up?.edge == .up)
        keyPoster.keyUp(.f15)
        pump(0.18)

        let keyDowns = observations.filter { $0.type == .keyDown && $0.keyCode == Int64(KeyChord.f15.keyCode) }
        let keyUps = observations.filter { $0.type == .keyUp && $0.keyCode == Int64(KeyChord.f15.keyCode) }
        check("F15 key down received by system (keyCode 113)", !keyDowns.isEmpty)
        check("F15 key up received by system (keyCode 113)", !keyUps.isEmpty)

        // 2. Pointer chain. Move the pointer into our own test window so clicks
        // cannot land on unrelated apps.
        let poster = PointerEventPoster()
        let testPoint = clickPointInTestWindow()
        CGWarpMouseCursorPosition(testPoint)
        pump(0.12)
        observations.removeAll()

        poster.move(dx: 12, dy: 8)
        pump(0.16)
        let moveEvent = observations.first { $0.type == .mouseMoved }
        if let moveEvent {
            let movedCorrectly = abs(moveEvent.location.x - (testPoint.x + 12)) <= 1.5
                && abs(moveEvent.location.y - (testPoint.y + 8)) <= 1.5
            check("Pointer move received by system (dx=12, dy=8)", movedCorrectly)
        } else {
            check("Pointer move received by system (dx=12, dy=8)", false)
        }

        observations.removeAll()
        poster.click(.left, count: 1)
        pump(0.18)
        check("Left click received by system",
              observations.contains { $0.type == .leftMouseDown }
                && observations.contains { $0.type == .leftMouseUp })

        observations.removeAll()
        poster.click(.right, count: 1)
        pump(0.18)
        check("Right click received by system",
              observations.contains { $0.type == .rightMouseDown }
                && observations.contains { $0.type == .rightMouseUp })

        observations.removeAll()
        poster.scroll(pixelX: 3, pixelY: -7)
        pump(0.18)
        let scroll = observations.first { $0.type == .scrollWheel }
        check("Continuous pixel scroll received by system (x=3, y=-7, continuous=1)",
              scroll?.scrollX == 3 && scroll?.scrollY == -7 && scroll?.continuous == 1)

        // 3. Physical-button chain: left button held for drag, then released.
        observations.removeAll()
        poster.buttonDown(.left)
        pump(0.05)
        poster.move(dx: 6, dy: 0)
        pump(0.08)
        poster.buttonUp(.left)
        pump(0.16)
        check("Left button down/drag/up received by system",
              observations.contains { $0.type == .leftMouseDown }
                && observations.contains { $0.type == .leftMouseDragged }
                && observations.contains { $0.type == .leftMouseUp })

        if let originalPointer {
            CGWarpMouseCursorPosition(originalPointer)
        }
        tearDown()

        write("RESULT pass=\(passCount) fail=\(failCount)")
        return failCount == 0 ? 0 : 1
    }

    private func check(_ name: String, _ condition: Bool) {
        let label = L10n.string(name)
        if condition {
            passCount += 1
            write("PASS  \(label)")
        } else {
            failCount += 1
            write("FAIL  \(label)")
        }
    }

    private func write(_ line: String) {
        print(line)
        fflush(stdout)
        let text = line + "\n"
        if FileManager.default.fileExists(atPath: resultURL.path) {
            if let handle = try? FileHandle(forWritingTo: resultURL) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: Data(text.utf8))
                try? handle.close()
            }
        } else {
            try? Data(text.utf8).write(to: resultURL)
        }
    }

    private func installEventTap() -> Bool {
        let mask: CGEventMask = [
            CGEventType.keyDown, .keyUp, .flagsChanged,
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .scrollWheel,
        ].reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                Unmanaged<DriverSelfTest>.fromOpaque(userInfo).takeUnretainedValue().observe(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: context
        ) else { return false }
        eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func observe(type: CGEventType, event: CGEvent) {
        observations.append(Observation(
            type: type,
            keyCode: event.getIntegerValueField(.keyboardEventKeycode),
            flags: event.flags,
            location: event.location,
            clickState: event.getIntegerValueField(.mouseEventClickState),
            scrollY: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            scrollX: event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2),
            continuous: event.getIntegerValueField(.scrollWheelEventIsContinuous)
        ))
    }

    private func prepareTestWindow() {
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 220))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 220),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = L10n.format("%@ Event Self-Test", AppInfo.localizedName)
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        pump(0.25)
    }

    private func clickPointInTestWindow() -> CGPoint {
        guard let window, let screen = NSScreen.main else { return CGPoint(x: 300, y: 300) }
        let frame = window.frame
        return CGPoint(
            x: frame.midX,
            y: screen.frame.height - frame.midY
        )
    }

    private func tearDown() {
        if let eventTap {
            CGEvent.tapEnable(tap: eventTap, enable: false)
        }
        if let tapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        }
        tapSource = nil
        eventTap = nil
        window?.close()
        window = nil
    }

    private func pump(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }
}
