// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Modifiers that can be attached to a mapped key.
public struct KeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let control = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let command = KeyModifiers(rawValue: 1 << 3)
}

/// A macOS virtual key code plus optional modifiers.
public struct KeyChord: Codable, Equatable, Hashable, Sendable {
    public var keyCode: UInt16
    public var modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers = []) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Default requested by the user: the voice key becomes F15.
    public static let f15 = KeyChord(keyCode: 113)

    public var displayName: String {
        let prefix = [
            (KeyModifiers.control, "⌃"),
            (KeyModifiers.option, "⌥"),
            (KeyModifiers.shift, "⇧"),
            (KeyModifiers.command, "⌘"),
        ]
        .filter { modifiers.contains($0.0) }
        .map(\.1)
        .joined()
        return prefix + KeyNames.name(for: keyCode)
    }
}

/// macOS virtual key-code names (ANSI positions), independent of the current
/// keyboard layout. CGEvent posts virtual key codes, not characters.
public enum KeyNames {
    private static let names: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "Return",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space",
        50: "`", 51: "Backspace", 52: "⌤", 53: "Esc", 54: "⌘ Right", 55: "⌘ Left",
        56: "⇧ Left", 57: "⇪", 58: "⌥ Left", 59: "⌃ Left", 60: "⇧ Right",
        61: "⌥ Right", 62: "⌃ Right", 63: "Fn",
        64: "F17", 65: ".", 66: "⌦", 67: "*", 68: "-", 69: "+", 70: "⌧",
        71: "⌧", 72: "Volume Up", 73: "Volume Down", 74: "Mute",
        75: "/", 76: "⌤", 77: "⌧", 78: "-", 79: "F18", 80: "F19",
        81: "=", 82: "0", 83: "1", 84: "2", 85: "3", 86: "4", 87: "5",
        88: "6", 89: "7", 90: "F20", 91: "8", 92: "9", 93: "¥", 94: "_",
        95: ",", 96: "F5", 97: "F6", 98: "F7", 99: "F3", 100: "F8",
        101: "F9", 102: "¥", 103: "F11", 104: "⎋", 105: "F13", 106: "F16",
        107: "F14", 108: "⎋", 109: "F10", 110: "Menu", 111: "F12",
        112: "⎋", 113: "F15", 114: "Help", 115: "Home", 116: "Page Up",
        117: "Forward Delete", 118: "F4", 119: "End", 120: "F2", 121: "Page Down",
        122: "F1", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]

    public static func name(for keyCode: UInt16) -> String {
        names[keyCode] ?? String(format: "Key 0x%02X", keyCode)
    }

    /// Fixed set of single-key targets offered by the one mapping picker.
    public static let functionKeys: [KeyChord] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
        103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ].map { KeyChord(keyCode: UInt16($0)) }

    public static let editingKeys: [KeyChord] = [
        53, 48, 49, 36, 51, 117, 115, 119, 116, 121, 123, 124, 125, 126,
    ].map { KeyChord(keyCode: UInt16($0)) }

    /// A–Z in alphabetical order.
    public static let letterKeys: [KeyChord] = [
        0, 11, 8, 2, 14, 3, 5, 4, 34, 38, 40, 37, 46,
        45, 31, 35, 12, 15, 1, 17, 32, 9, 13, 7, 6, 16,
    ].map { KeyChord(keyCode: UInt16($0)) }

    /// 1–9 then 0.
    public static let digitKeys: [KeyChord] = [
        18, 19, 20, 21, 23, 22, 26, 28, 25, 29,
    ].map { KeyChord(keyCode: UInt16($0)) }

    public static let symbolKeys: [KeyChord] = [
        27, 24, 33, 30, 42, 41, 39, 43, 47, 44, 50,
    ].map { KeyChord(keyCode: UInt16($0)) }

    public static let selectableGroups: [KeyGroup] = [
        KeyGroup(title: "Function Keys", chords: functionKeys),
        KeyGroup(title: "Editing & Navigation", chords: editingKeys),
        KeyGroup(title: "Letters", chords: letterKeys),
        KeyGroup(title: "Digits", chords: digitKeys),
        KeyGroup(title: "Symbols", chords: symbolKeys),
    ]
}

public struct KeyGroup: Sendable {
    public let title: String
    public let chords: [KeyChord]

    public init(title: String, chords: [KeyChord]) {
        self.title = title
        self.chords = chords
    }
}
