// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct StatusTab: View {
    @ObservedObject var model: AppModel

    private var statusColor: Color {
        switch model.connectionState {
        case .connected: return .green
        case .waitingForPermission, .waitingForDevice: return .orange
        case .failed: return .red
        }
    }

    private var statusIcon: String {
        switch model.connectionState {
        case .connected: return "checkmark.circle.fill"
        case .waitingForPermission, .waitingForDevice: return "clock.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private var showClearLogsBinding: Binding<Bool> {
        Binding(
            get: { model.showClearLogsConfirmation },
            set: { model.showClearLogsConfirmation = $0 }
        )
    }

    private var loginItemBinding: Binding<Bool> {
        Binding(
            get: { model.loginItemEnabled },
            set: { model.setLoginItemEnabled($0) }
        )
    }

    private var logUsageText: String {
        let snapshot = model.logSnapshot
        return "\(formattedByteCount(snapshot.totalBytes)) / \(formattedByteCount(snapshot.maxTotalBytes))"
    }

    var body: some View {
        SettingsPage(title: SettingsTab.status.title, subtitle: SettingsTab.status.subtitle) {
            Section("Connection") {
                LabeledContent {
                    StatusValue(
                        text: model.connectionState.title,
                        systemImage: statusIcon,
                        tint: statusColor
                    )
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "Smartisan TNT go")
                            .font(.headline)
                        Text(model.connectionState.detail)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let error = model.lastErrorText {
                    NoticeRow(text: error, style: .error)
                }
            }

            Section("Permissions") {
                permissionRow(
                    title: L10n.string("Input Monitoring"),
                    detail: L10n.string("Read raw reports from the TNT Go keyboard composite interface and the touchscreen interface (the keyboard and touchpad share the composite interface)"),
                    granted: model.inputMonitoringGranted
                )
                permissionRow(
                    title: L10n.string("Accessibility"),
                    detail: L10n.string("Send voice-key, pointer, trackpad, touchscreen and virtual-keyboard events"),
                    granted: model.accessibilityGranted
                )

                HStack(spacing: 10) {
                    Button("Refresh") { model.refreshNow() }
                        .buttonStyle(.bordered)
                    if !model.inputMonitoringGranted {
                        Button("Open Input Monitoring Settings") { model.openInputMonitoringSettings() }
                            .buttonStyle(.bordered)
                    }
                    if !model.accessibilityGranted {
                        Button("Open Accessibility Settings") { model.openAccessibilitySettings() }
                            .buttonStyle(.bordered)
                    }
                    Spacer(minLength: 8)
                    if model.inputMonitoringGranted && model.accessibilityGranted {
                        Button("Request Permissions") { model.requestPermissions() }
                            .buttonStyle(.bordered)
                    } else {
                        Button("Request Permissions") { model.requestPermissions() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("Startup") {
                Toggle(isOn: loginItemBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at Login")
                        Text("Run quietly in the menu bar after you log in to your Mac. First move the app into your Applications folder.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                if let error = model.loginItemError {
                    NoticeRow(text: error, style: .error)
                }
            }

            Section {
                LabeledContent {
                    Button("Open Logs") { model.openLogLocation() }
                        .buttonStyle(.bordered)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Local Log")
                        Text(verbatim: "~/Library/Logs/TNTGoDriver/driver.log")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                LabeledContent("Space Used") {
                    Text(logUsageText)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $model.diagnosticsLoggingEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Detailed Diagnostic Logging")
                        Text("Record high-frequency details such as pointer movement and scrolling for troubleshooting only. Turns off automatically after a restart.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(model.diagnosticsForcedByEnvironment)

                Toggle(isOn: $model.rawHIDReportsEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Record Raw HID Reports")
                        Text("For troubleshooting only: records touchpad contacts, media keys and voice-key reports. Keyboard reports keep only the redacted voice-key byte and never record normal typing. Turns off automatically after a restart.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(model.rawReportsForcedByEnvironment)

                if model.diagnosticsForcedByEnvironment || model.rawReportsForcedByEnvironment {
                    Text("Some diagnostic logging was forced on for this run by an environment variable. It returns to off after a restart once the variable is removed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack {
                    Button("Clear Logs", role: .destructive) {
                        model.showClearLogsConfirmation = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.logSnapshot.totalBytes == 0)
                    Spacer()
                }
                .padding(.vertical, 2)
            } header: {
                Text("Logs & Diagnostics")
            } footer: {
                Text("Regular activity logs are always recorded and rotate automatically: the current and previous files hold about 2.5 MB each (about 5 MB total), and the oldest content is overwritten when full. Both diagnostic switches default to off and do not persist across restarts; logs stay on this Mac.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            CollapsibleSection("How It Works & Privacy") {
                VStack(alignment: .leading, spacing: 12) {
                    InfoLine(
                        icon: "mic.fill",
                        title: L10n.string("Voice Key"),
                        text: L10n.string("Converts the TNT Go keyboard's dedicated voice key into the selected key, F15 by default. The signal source is fixed; you only choose the target key.")
                    )
                    InfoLine(
                        icon: "hand.tap.fill",
                        title: L10n.string("Touchpad"),
                        text: L10n.string("Converts touchpad reports from the keyboard composite interface into pointer movement, clicks, dragging, scrolling and multi-finger system gestures.")
                    )
                    InfoLine(
                        icon: "hand.point.up.left",
                        title: L10n.string("Screen Touch & Virtual Keyboard"),
                        text: L10n.string("Reads the TNT Go screen's separate touch interface and turns it into taps, scrolling, dragging and multi-finger gestures, with a four-finger swipe to bring up the floating keyboard.")
                    )
                    InfoLine(
                        icon: "speaker.wave.2.fill",
                        title: L10n.string("Audio"),
                        text: L10n.string("The TNT Go USB speaker does not declare volume control, so software volume uses a dedicated virtual audio device to apply system volume to the actual audio.")
                    )
                    InfoLine(
                        icon: "lock.shield.fill",
                        title: L10n.string("Permissions & Privacy"),
                        text: L10n.string("Reads only the TNT Go interfaces; runs locally with no network access, no data uploads and no recording of ordinary keystrokes.")
                    )
                }
                .padding(.vertical, 4)
            }
        }
        .confirmationDialog(
            "Clear Local Logs?",
            isPresented: showClearLogsBinding,
            titleVisibility: .visible
        ) {
            Button("Clear Logs", role: .destructive) { model.clearLogs() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the current log and the previous rotated log. This cannot be undone.")
        }
    }

    private func permissionRow(title: String, detail: String, granted: Bool) -> some View {
        LabeledContent {
            StatusValue(
                text: granted ? L10n.string("Granted") : L10n.string("Not Granted"),
                systemImage: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                tint: granted ? .green : .orange
            )
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
