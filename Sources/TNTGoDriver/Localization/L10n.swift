// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Localized product name from `InfoPlist.strings`, with a safe fallback when
/// the executable runs outside an assembled app bundle.
enum AppInfo {
    static let fallbackName = "TNT Go Bridge"

    static var localizedName: String {
        if let name = Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String,
           !name.isEmpty {
            return name
        }
        if let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !name.isEmpty {
            return name
        }
        return fallbackName
    }
}

/// Strings that are not passed through a SwiftUI `LocalizedStringKey` literal
/// (menus, model messages, accessibility labels and custom view parameters)
/// resolve through the main bundle's `Localizable.strings`.
enum L10n {
    static func string(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: "Localizable")
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        String(format: string(key), locale: Locale.current, arguments: arguments)
    }

    static func joinedList(_ items: [String]) -> String {
        ListFormatter.localizedString(byJoining: items)
    }
}
