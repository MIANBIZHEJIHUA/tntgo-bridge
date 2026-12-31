// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct AudioTab: View {
    @ObservedObject var model: AppModel

    private var audio: VirtualAudioRouter { model.audio }

    private var showUninstallBinding: Binding<Bool> {
        Binding(
            get: { audio.showUninstallConfirmation },
            set: { audio.showUninstallConfirmation = $0 }
        )
    }

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { audio.volume },
            set: { audio.setVolume($0) }
        )
    }

    private var driverPillText: String {
        if audio.installInProgress { return L10n.string("Installing") }
        if audio.uninstallInProgress { return L10n.string("Uninstalling") }
        return audio.driverInstalled ? L10n.string("Installed") : L10n.string("Not Installed")
    }

    private var driverPillColor: Color {
        if audio.installInProgress || audio.uninstallInProgress { return .orange }
        return audio.driverInstalled ? .green : .secondary
    }

    private var driverPillIcon: String {
        if audio.installInProgress || audio.uninstallInProgress { return "clock.fill" }
        return audio.driverInstalled ? "checkmark.circle.fill" : "circle.dashed"
    }

    private var volumePercentText: String {
        "\(Int((audio.volume * 100).rounded()))%"
    }

    var body: some View {
        SettingsPage(title: SettingsTab.audio.title, subtitle: SettingsTab.audio.subtitle) {
            Section {
                LabeledContent {
                    StatusValue(
                        text: driverPillText,
                        systemImage: driverPillIcon,
                        tint: driverPillColor
                    )
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("TNT Go Volume")
                            .font(.headline)
                        Text(audio.statusMessage)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent("Virtual Audio Driver") {
                    StatusValue(
                        text: audio.virtualDevicePresent
                            ? L10n.string("Loaded")
                            : (audio.driverInstalled
                                ? L10n.string("Installed, Waiting to Load")
                                : L10n.string("Not Installed")),
                        systemImage: audio.virtualDevicePresent ? "checkmark.circle.fill" : "circle.dashed",
                        tint: audio.virtualDevicePresent ? .green : .secondary
                    )
                }

                LabeledContent("TNT Go USB Speaker") {
                    StatusValue(
                        text: audio.physicalSpeakerPresent
                            ? L10n.string("Connected")
                            : L10n.string("Not Found"),
                        systemImage: audio.physicalSpeakerPresent ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                        tint: audio.physicalSpeakerPresent ? .green : .orange
                    )
                }

                LabeledContent("Volume Routing") {
                    StatusValue(
                        text: audio.isRouting
                            ? L10n.format("Active · %@", audio.transportDescription)
                            : L10n.string("Not Enabled"),
                        systemImage: audio.isRouting ? "checkmark.circle.fill" : "circle.dashed",
                        tint: audio.isRouting ? .green : .secondary
                    )
                }

                if audio.virtualDevicePresent {
                    LabeledContent("Volume") {
                        HStack(spacing: 10) {
                            Button {
                                audio.toggleMute()
                            } label: {
                                Image(systemName: audio.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .frame(width: 20)
                            }
                            .buttonStyle(.borderless)
                            .disabled(!audio.isRouting || !audio.muteAvailable)
                            .help(audio.isMuted ? L10n.string("Unmute") : L10n.string("Mute"))
                            .accessibilityLabel(audio.isMuted ? L10n.string("Unmute") : L10n.string("Mute"))

                            Slider(value: volumeBinding, in: 0...1) {
                                Text("Volume")
                            }
                            .labelsHidden()
                            .disabled(!audio.isRouting || !audio.volumeAvailable)
                            .accessibilityValue(volumePercentText)

                            Text(volumePercentText)
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }

                if audio.isMuted && audio.isRouting {
                    NoticeRow(text: L10n.string("Currently muted."), style: .warning)
                }

                if let error = audio.lastError {
                    NoticeRow(text: error, style: .error)
                }
            } header: {
                Text("Current Status")
            } footer: {
                Text(audio.virtualDevicePresent
                     ? (audio.isRouting
                        ? L10n.string("This volume is the same as system volume, the media keys and each app's volume slider.")
                        : L10n.string("After software volume is enabled, adjust it here, with system volume or with the media keys."))
                     : L10n.string("The TNT Go USB speaker declares mute but not volume, so software volume uses a virtual audio device."))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            Section("Virtual Audio Driver") {
                if !audio.driverInstalled {
                    HStack(spacing: 10) {
                        Button("Install Driver…") { audio.install() }
                            .buttonStyle(.borderedProminent)
                            .disabled(!audio.canInstall || audio.installInProgress || audio.uninstallInProgress)
                        Button("Refresh") { audio.refresh() }
                            .buttonStyle(.bordered)
                            .disabled(audio.installInProgress || audio.uninstallInProgress)
                        Spacer()
                    }
                    .padding(.vertical, 2)
                } else {
                    HStack(spacing: 10) {
                        if audio.isRouting {
                            Button("Deactivate Software Volume") { audio.deactivate() }
                                .buttonStyle(.bordered)
                        } else {
                            Button("Enable Software Volume") { _ = audio.activate() }
                                .buttonStyle(.borderedProminent)
                                .disabled(!audio.canActivate)
                        }

                        Button("Remove Driver…", role: .destructive) {
                            audio.showUninstallConfirmation = true
                        }
                        .buttonStyle(.bordered)
                        .disabled(audio.installInProgress || audio.uninstallInProgress)

                        Spacer()

                        Button("Refresh") { audio.refresh() }
                            .buttonStyle(.bordered)
                            .disabled(audio.installInProgress || audio.uninstallInProgress)
                    }
                    .padding(.vertical, 2)
                }

                if audio.installInProgress || audio.uninstallInProgress {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(audio.installInProgress
                             ? L10n.string("Enter your administrator password in the system authorization window. The virtual audio driver is detected automatically after installation.")
                             : L10n.string("Enter your administrator password in the system authorization window to remove the virtual audio driver."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Section("How It Works") {
                Text("The TNT Go USB speaker only declares “mute” to macOS, not “volume”, so the system cannot apply volume to it. After software volume is enabled, system output switches to a dedicated “TNT Go Volume” virtual audio device; system volume, the media keys and each app's volume slider all read and write that device, and the driver applies volume to the audio sent to TNT Go in real time before playing it through the physical speaker.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
                Text("The virtual audio device is output-only and does not create a virtual microphone; default input still uses the TNT Go physical microphone. When you deactivate software volume, quit the app or unplug TNT Go, system output switches back to the physical speaker automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }

            Section("Installation & License") {
                Text("The virtual audio driver is installed in /Library/Audio/Plug-Ins/HAL. The first installation or removal opens a system administrator authorization window and restarts coreaudiod; SIP does not need to be disabled and this is not a kernel extension. The driver is built from Existential Audio's BlackHole v0.7.1 source under the GNU GPL v3 license; the complete source and license are provided with the project.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
        }
        .onAppear { audio.refresh() }
        .confirmationDialog(
            "Remove Virtual Audio Driver?",
            isPresented: showUninstallBinding,
            titleVisibility: .visible
        ) {
            Button("Remove Driver", role: .destructive) { audio.uninstall() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the “TNT Go 音量” driver and restarts the audio service. The TNT Go speaker will then output at its physical maximum volume.")
        }
    }
}
