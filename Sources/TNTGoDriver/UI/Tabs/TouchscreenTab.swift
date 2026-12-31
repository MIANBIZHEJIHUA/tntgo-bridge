// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct TouchscreenTab: View {
    @ObservedObject var model: AppModel

    private var touchscreenStatusText: String {
        guard model.touchscreenEnabled else { return L10n.string("Disabled") }
        return model.touchscreenDeviceName == nil
            ? L10n.string("Waiting for Device")
            : L10n.string("Enabled")
    }

    private var touchscreenStatusColor: Color {
        guard model.touchscreenEnabled else { return .secondary }
        return model.touchscreenDeviceName == nil ? .orange : .green
    }

    private let gestureRows: [(String, String)] = [
        (L10n.string("Single-finger tap"), L10n.string("Left click (double-tap quickly for a double click)")),
        (L10n.string("Single-finger drag"), L10n.string("Scroll pages; release to coast with inertia")),
        (L10n.string("Press and hold about 0.4 seconds, then move"), L10n.string("Drag: select text, move windows and files")),
        (L10n.string("Drag sliders, scrollbars and title bars"), L10n.string("Drag the control directly without holding first")),
        (L10n.string("Two-finger tap"), L10n.string("Right click")),
        (L10n.string("Two-finger pinch"), L10n.string("Zoom centered between the two fingers")),
        (L10n.string("Three-finger swipe up"), L10n.string("Mission Control")),
        (L10n.string("Three-finger swipe left / right"), L10n.string("Switch desktops and full-screen apps")),
        (L10n.string("Four-finger swipe up / down"), L10n.string("Show / hide the floating virtual keyboard")),
        (L10n.string("Tap the virtual keyboard"), L10n.string("Type characters, space, arrow keys and shortcuts")),
        (L10n.string("Drag the bar at the top of the keyboard"), L10n.string("Move the keyboard; the button at top right switches between full and mini layouts")),
        (L10n.string("Touchscreen and touchpad"), L10n.string("The two interfaces work independently and can be used together")),
    ]

    var body: some View {
        SettingsPage(title: SettingsTab.touchscreen.title, subtitle: SettingsTab.touchscreen.subtitle) {
            Section("Device") {
                Toggle(isOn: $model.touchscreenEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Screen Touch")
                        Text("Tap, scroll, press and drag, and pinch to zoom directly on the TNT Go screen. When off, the touchscreen stops sending input.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                LabeledContent {
                    StatusValue(
                        text: touchscreenStatusText,
                        systemImage: model.touchscreenDeviceName == nil ? "hourglass" : "checkmark.circle.fill",
                        tint: touchscreenStatusColor
                    )
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.touchscreenDeviceName ?? L10n.string("Waiting for TNT Go touchscreen"))
                        Text(model.touchscreenDeviceName == nil
                             ? L10n.string("Make sure TNT Go is connected and Input Monitoring permission is granted.")
                             : L10n.string("Connected. The touchscreen works independently of the keyboard/touchpad interface."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                LabeledContent("Map to Display") {
                    Picker("Map to Display", selection: $model.touchscreenDisplayID) {
                        Text("Automatic (prefer external display)").tag(UInt32(0))
                        ForEach(model.touchscreenDisplayOptions) { screen in
                            Text(screen.title).tag(screen.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(minWidth: 200, maxWidth: 280)
                }
                .disabled(!model.touchscreenEnabled)

                if model.touchscreenHIDOpenFailed {
                    NoticeRow(
                        text: L10n.string("The touchscreen HID interface could not be opened. Make sure Input Monitoring permission is enabled; if the permission just changed, restart this app."),
                        style: .warning
                    )
                }
                if !model.accessibilityGranted {
                    NoticeRow(
                        text: L10n.string("Accessibility permission is not granted: the touchscreen can be read, but clicks, scrolling, dragging and pinch gestures cannot be sent yet. Enable it on the Status tab."),
                        style: .warning
                    )
                }
            }

            Section {
                Toggle(isOn: $model.touchscreenKeyboardEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Four-finger swipe up shows the virtual keyboard")
                        Text("Swipe up with four fingers on the touchscreen to show the floating keyboard and swipe down to hide it. Tap its keys directly on the touchscreen.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(!model.touchscreenEnabled)

                HStack(spacing: 10) {
                    Button("Show Virtual Keyboard") { model.showFloatingKeyboard() }
                    Button("Hide Virtual Keyboard") { model.hideFloatingKeyboard() }
                    Spacer()
                }
                .buttonStyle(.bordered)
                .disabled(!model.touchscreenEnabled || !model.touchscreenKeyboardEnabled)
                .padding(.vertical, 2)
            } header: {
                Text("Virtual Keyboard")
            } footer: {
                Text("You can also drag the keyboard by its top bar and use the top-right button to switch between full and mini layouts.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            CollapsibleSection("Touch Gestures") {
                GestureGrid(rows: gestureRows)
                    .padding(.vertical, 4)
            }

            CollapsibleSection("Working Mode") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Native touchscreen gestures in macOS 27 are currently available only on recent MacBook Pro models with built-in touchscreens, and external touchscreens cannot yet be bound to a display through public APIs. This app therefore integrates the MIT-licensed TouchMyMac user-space touch core: it reads the real HID contacts from the TNT Go screen and sends click, scroll, drag, gesture and virtual-keyboard events to macOS.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineSpacing(2)
                    Text("The touchscreen uses the existing Input Monitoring and Accessibility permissions; no kernel extensions, system extensions or extra software are required. The floating virtual keyboard also comes from TouchMyMac and is distributed with this project under the MIT license.")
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
