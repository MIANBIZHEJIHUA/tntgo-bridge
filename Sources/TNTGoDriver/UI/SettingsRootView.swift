// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case status
    case voice
    case touchpad
    case touchscreen
    case audio

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .status: return "checkmark.shield"
        case .voice: return "mic.fill"
        case .touchpad: return "hand.tap.fill"
        case .touchscreen: return "hand.point.up.left"
        case .audio: return "speaker.wave.2.fill"
        }
    }

    var title: String {
        switch self {
        case .status: return L10n.string("Status")
        case .voice: return L10n.string("Voice Key")
        case .touchpad: return L10n.string("Touchpad")
        case .touchscreen: return L10n.string("Screen Touch")
        case .audio: return L10n.string("Audio")
        }
    }

    var subtitle: String {
        switch self {
        case .status:
            return L10n.string("Connection, permissions, startup options and local logs")
        case .voice:
            return L10n.string("Map the TNT Go voice key to a standard key")
        case .touchpad:
            return L10n.string("Pointer, taps, scrolling and multi-finger gestures")
        case .touchscreen:
            return L10n.string("Screen touch, display mapping and the floating keyboard")
        case .audio:
            return L10n.string("TNT Go speaker volume and the virtual audio device")
        }
    }
}

struct SettingsRootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            minWidth: 780,
            idealWidth: 860,
            maxWidth: .infinity,
            minHeight: 560,
            idealHeight: 620,
            maxHeight: .infinity
        )
    }

    private var sidebar: some View {
        List(selection: $model.settingsTab) {
            Section("Overview") {
                sidebarRow(.status)
            }
            Section("Input & Audio") {
                ForEach(SettingsTab.allCases.filter { $0 != .status }) { tab in
                    sidebarRow(tab)
                }
            }
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "keyboard")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(AppInfo.localizedName)
                            .font(.caption.weight(.medium))
                        Text(model.connectionState.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(model.connectionState.title)
                }
                .padding(.vertical, 2)
            }
        }
        .listStyle(.sidebar)
        .frame(width: 200)
    }

    private func sidebarRow(_ tab: SettingsTab) -> some View {
        Label(tab.title, systemImage: tab.icon)
            .tag(tab)
    }

    private var statusColor: Color {
        switch model.connectionState {
        case .connected: return .green
        case .waitingForPermission, .waitingForDevice: return .orange
        case .failed: return .red
        }
    }

    @ViewBuilder
    private var detail: some View {
        let tab = model.settingsTab
        switch tab {
        case .status: StatusTab(model: model)
        case .voice: VoiceTab(model: model)
        case .touchpad: TouchpadTab(model: model)
        case .touchscreen: TouchscreenTab(model: model)
        case .audio: AudioTab(model: model)
        }
    }
}
