// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI

struct TouchpadTab: View {
    @ObservedObject var model: AppModel

    private var gestureRows: [(String, String)] {
        var rows: [(String, String)] = [
            (L10n.string("Single-finger slide"), L10n.string("Move pointer")),
            (L10n.string("Single-finger tap (or physical press)"), L10n.string("Left click")),
            (L10n.string("Press and slide"), L10n.string("Drag windows or select text")),
            (L10n.string("Two-finger slide"), L10n.string("Scroll pages")),
            (L10n.string("Two-finger tap / physical two-finger press"), L10n.string("Right click")),
            (L10n.string("Physical trackpad press"), L10n.string("Left button down and up")),
        ]
        if model.threeFingerDragEnabled {
            rows.append((
                L10n.string("Three-finger press and slide"),
                L10n.string("Move the pointer while holding the left button: drag windows or select text")
            ))
        } else if model.threeFingerGesturesEnabled {
            rows.append((
                L10n.string("Three-finger swipe left/right"),
                L10n.string("Switch desktops (system gesture)")
            ))
            rows.append((
                L10n.string("Three-finger swipe up / down"),
                L10n.string("Mission Control / App Exposé (system gesture)")
            ))
        }
        rows.append((
            L10n.string("Four-finger slide"),
            L10n.string("Switch desktops / Mission Control / App Exposé (system gesture)")
        ))
        rows.append((
            L10n.string("Four-finger pinch / spread"),
            L10n.string("Launchpad / Show Desktop (system gesture)")
        ))
        return rows
    }

    var body: some View {
        SettingsPage(title: SettingsTab.touchpad.title, subtitle: SettingsTab.touchpad.subtitle) {
            Section {
                Toggle(isOn: $model.touchpadEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Trackpad")
                        Text("Reads the touchpad area on the TNT Go keyboard and generates pointer, click and scroll events.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                LabeledSliderRow(
                    title: L10n.string("Pointer Speed"),
                    value: $model.pointerSpeed,
                    range: 0.35...2.0,
                    valueText: String(format: "%.2f×", model.pointerSpeed),
                    accessibilityValueText: L10n.format("%.2f times", model.pointerSpeed)
                )

                Toggle(isOn: $model.tapToClick) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tap Trackpad = Left Click")
                        Text("Two-finger tap = right click; when off, only a physical press is used.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            } header: {
                Text("Pointer & Clicking")
            } footer: {
                Text("Pointer speed controls single-finger sensitivity; while dragging, movement automatically follows 1:1. Changes take effect immediately.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            Section {
                Toggle(isOn: $model.scrollEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Two-finger Scrolling")
                        Text("Slide up/down or left/right with two fingers to scroll.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)

                LabeledSliderRow(
                    title: L10n.string("Scroll Speed"),
                    value: $model.scrollSpeed,
                    range: 0.3...3.0,
                    valueText: String(format: "%.2f×", model.scrollSpeed),
                    accessibilityValueText: L10n.format("%.2f times", model.scrollSpeed)
                )
                .disabled(!model.scrollEnabled)

                Toggle(isOn: $model.reverseScroll) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reverse Scroll Direction")
                        Text(verbatim: L10n.format(
                            "System “Natural scrolling” is currently %@. This switch reverses scrolling once more on top of that setting.",
                            model.naturalScrollingEnabled ? L10n.string("On") : L10n.string("Off")
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
                .disabled(!model.scrollEnabled)
            } header: {
                Text("Scrolling")
            }

            Section {
                Toggle(isOn: $model.threeFingerDragEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Three-finger Drag")
                        Text("Press and slide with three fingers to move the pointer while holding the left button: drag windows or select text. This matches “Three Finger Drag” in macOS trackpad settings.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $model.threeFingerGesturesEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Three-finger Swipe")
                        Text("Swipe left or right to switch desktops; swipe up for Mission Control; swipe down for App Exposé. Choose either this or “Three-finger Drag”.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)

                Toggle(isOn: $model.fourFingerGesturesEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Four-finger Swipe & Pinch")
                        Text("Four-finger swipes also switch desktops, open Mission Control and show app windows; pinch opens Launchpad and spread shows the desktop.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .toggleStyle(.switch)
            } header: {
                Text("Multi-finger Gestures & Drag")
            } footer: {
                Text("Three-finger Drag and Three-finger Swipe are mutually exclusive; on first launch this follows your Mac trackpad's three-finger drag setting. The driver recognizes four-finger gestures and hands them to the macOS system gesture channel.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }

            if !model.accessibilityGranted {
                Section {
                    NoticeRow(
                        text: L10n.string("Accessibility permission is not granted: trackpad reports can be read, but pointer, click and scroll events cannot be sent yet. Enable it on the Status tab."),
                        style: .warning
                    )
                }
            }

            CollapsibleSection("Gesture Reference") {
                GestureGrid(rows: gestureRows)
                    .padding(.vertical, 4)
            }

            Section {
                HStack {
                    Button("Restore Defaults") { model.resetTouchpadDefaults() }
                        .buttonStyle(.bordered)
                    Spacer()
                    Text("Changes take effect immediately.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            } footer: {
                Text("Single-finger pointer/clicks, two-finger scrolling and three-finger dragging send mouse and scroll events from the driver; four-finger system gestures use the macOS system gesture channel; for screen touch, see the Screen Touch tab.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
        }
    }
}
