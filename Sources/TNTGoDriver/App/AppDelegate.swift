// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Combine
import SwiftUI
import TNTGoCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setUpStatusItem()
        model.start()

        model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.updateStatusItem() }
            }
            .store(in: &cancellables)

        let defaults = UserDefaults.standard
        let firstLaunch = !defaults.bool(forKey: "tntgo.hasShownSettings")
        defaults.set(true, forKey: "tntgo.hasShownSettings")
        let wantsSettings = CommandLine.arguments.contains("--settings")
            || firstLaunch
            || !model.inputMonitoringGranted
            || !model.accessibilityGranted
        if wantsSettings {
            DispatchQueue.main.async { [weak self] in
                self?.openSettings()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openSettings() }
        return false
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            if let icon = menuBarTemplateIcon() {
                button.image = icon
            } else {
                // Development fallback when running outside the assembled app.
                let image = NSImage(
                    systemSymbolName: "keyboard",
                    accessibilityDescription: AppInfo.localizedName
                )
                image?.isTemplate = true
                button.image = image
            }
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusItem()
    }

    /// Loads the full logo as a monochrome template. AppKit tints template
    /// images automatically, so the mark follows the menu bar appearance in
    /// both light and dark modes.
    private func menuBarTemplateIcon() -> NSImage? {
        let icon = NSImage(size: NSSize(width: 18, height: 18))
        for suffix in ["", "@2x"] {
            guard let url = Bundle.main.url(
                forResource: "TNTGoMenuBarTemplate\(suffix)",
                withExtension: "png"
            ),
            let data = try? Data(contentsOf: url),
            let representation = NSBitmapImageRep(data: data) else { continue }
            representation.size = NSSize(width: 18, height: 18)
            icon.addRepresentation(representation)
        }
        guard !icon.representations.isEmpty else { return nil }
        icon.isTemplate = true
        icon.accessibilityDescription = AppInfo.localizedName
        return icon
    }

    private func updateStatusItem() {
        let status: String
        switch model.connectionState {
        case .connected: status = L10n.string("Connected")
        case .waitingForPermission: status = L10n.string("Waiting for Input Monitoring permission")
        case .waitingForDevice: status = L10n.string("Waiting for Device")
        case .failed: status = L10n.string("Connection Error")
        }
        statusItem?.button?.toolTip = L10n.format("%@: %@", AppInfo.localizedName, status)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let statusTitle: String
        switch model.connectionState {
        case .connected:
            statusTitle = L10n.string("TNT Go: Connected")
        case .waitingForPermission:
            statusTitle = L10n.string("TNT Go: Waiting for Input Monitoring permission")
        case .waitingForDevice:
            statusTitle = L10n.string("TNT Go: Waiting for Device")
        case .failed(let message):
            statusTitle = L10n.format("TNT Go: %@", message)
        }
        addDisabledItem(statusTitle, to: menu)
        let voiceValue = model.voiceRemapEnabled
            ? model.voiceMapping.displayName
            : L10n.string("Disabled")
        addDisabledItem(L10n.format("Voice key: %@", voiceValue), to: menu)
        addDisabledItem(
            L10n.format(
                "Trackpad: %@",
                model.touchpadEnabled ? L10n.string("Enabled") : L10n.string("Disabled")
            ),
            to: menu
        )

        if !model.inputMonitoringGranted || !model.accessibilityGranted {
            var missing: [String] = []
            if !model.inputMonitoringGranted { missing.append(L10n.string("Input Monitoring")) }
            if !model.accessibilityGranted { missing.append(L10n.string("Accessibility")) }
            addDisabledItem(
                L10n.format("Missing permissions: %@", L10n.joinedList(missing)),
                to: menu
            )
        }

        menu.addItem(.separator())
        let settings = NSMenuItem(
            title: L10n.string("Open Settings…"),
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        settings.target = self
        menu.addItem(settings)
        let refresh = NSMenuItem(
            title: L10n.string("Refresh Permissions & Devices"),
            action: #selector(refreshAction),
            keyEquivalent: ""
        )
        refresh.target = self
        menu.addItem(refresh)
        let logs = NSMenuItem(
            title: L10n.string("Show Logs"),
            action: #selector(openLogAction),
            keyEquivalent: ""
        )
        logs.target = self
        menu.addItem(logs)
        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: L10n.format("Quit %@", AppInfo.localizedName),
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    private func addDisabledItem(_ title: String, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    @objc private func openSettingsAction() {
        openSettings()
    }

    @objc private func refreshAction() {
        model.refreshNow()
    }

    @objc private func openLogAction() {
        _ = DriverLog.shared.fileURL
        NSWorkspace.shared.activateFileViewerSelecting([DriverLog.shared.fileURL])
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func openSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsRootView(model: model))
            let window = NSWindow(contentViewController: host)
            window.title = L10n.format("%@ Settings", AppInfo.localizedName)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.setContentSize(NSSize(width: 860, height: 620))
            window.contentMinSize = NSSize(width: 780, height: 560)
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
