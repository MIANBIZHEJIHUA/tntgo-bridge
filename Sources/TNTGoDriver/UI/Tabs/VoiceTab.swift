// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import TNTGoCore

struct VoiceTab: View {
    @ObservedObject var model: AppModel

    var body: some View {
        SettingsPage(title: SettingsTab.voice.title, subtitle: SettingsTab.voice.subtitle) {
            Section("Voice Key Mapping") {
                Toggle(isOn: $model.voiceRemapEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Voice Key Remapping")
                        Text("When off, pressing the voice key on TNT Go sends no key.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                HStack(alignment: .center, spacing: 16) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                        Image(systemName: "mic.fill")
                            .font(.title2.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Current Mapping")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(verbatim: L10n.format("Voice key  →  %@", model.voiceMapping.displayName))
                            .font(.system(.title2, design: .rounded).weight(.semibold))
                            .textSelection(.enabled)
                        Text(verbatim: L10n.format(
                            "Press the voice key on the TNT Go keyboard to send %@.",
                            model.voiceMapping.displayName
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                LabeledContent("Map to") {
                    Picker("Map to", selection: $model.voiceMapping) {
                        ForEach(Array(KeyNames.selectableGroups.enumerated()), id: \.offset) { _, group in
                            Section(L10n.string(group.title)) {
                                ForEach(group.chords, id: \.self) { chord in
                                    Text(chord.displayName).tag(chord)
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(minWidth: 180, maxWidth: 260)
                    .disabled(!model.voiceRemapEnabled)
                }
            }

            Section("Press Behavior") {
                Toggle(isOn: $model.voiceRepeatEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Repeat While Held")
                        Text("Matches a standard key: after about 0.45 seconds, the key repeats while held; when off, holding it sends the key only once.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
            }

            if !model.accessibilityGranted {
                Section {
                    NoticeRow(
                        text: L10n.format(
                            "Accessibility permission is not granted: the voice key is detected, but it cannot send %@ to other apps yet. Enable Accessibility on the Status tab.",
                            model.voiceMapping.displayName
                        ),
                        style: .warning
                    )
                }
            }

            CollapsibleSection("About the Voice Key") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The voice key's hardware signal has been verified on the device and is fixed in the app: standard keyboard report 1, HID usage 0xAC. No recording or retraining is needed.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                    Text("Just choose a target key under “Map to”. The list includes F1–F20, editing and navigation keys, letters A–Z, digits 0–9 and common symbols; F15 is the default.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                }
                .padding(.vertical, 4)
            }
        }
    }
}
