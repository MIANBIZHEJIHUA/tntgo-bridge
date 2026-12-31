// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Combine
import CoreGraphics
import Foundation
import IOKit
import ServiceManagement
import TouchMyMacCore
import TNTGoCore

struct TouchscreenDisplayOption: Identifiable, Equatable {
    let id: UInt32
    let name: String
    let isBuiltin: Bool

    var title: String {
        isBuiltin ? L10n.format("%@ (Built-in)", name) : name
    }
}

enum ConnectionState: Equatable {
    case waitingForPermission
    case waitingForDevice
    case connected
    case failed(String)

    var title: String {
        switch self {
        case .waitingForPermission: return L10n.string("Waiting for Permission")
        case .waitingForDevice: return L10n.string("Waiting for Device")
        case .connected: return L10n.string("Connected")
        case .failed: return L10n.string("Connection Error")
        }
    }

    var detail: String {
        switch self {
        case .waitingForPermission:
            return L10n.string("Input Monitoring permission is required to read the TNT Go keyboard and touchpad")
        case .waitingForDevice:
            return L10n.string("Connect via USB-C and turn on the TNT Go keyboard")
        case .connected:
            return L10n.string("Smartisan TNT go keyboard and touchpad interface is open")
        case .failed(let message):
            return message
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

final class AppModel: NSObject, ObservableObject {
    // MARK: Published status

    @Published private(set) var inputMonitoringGranted = false
    @Published private(set) var accessibilityGranted = false
    @Published private(set) var connectionState: ConnectionState = .waitingForPermission
    @Published private(set) var naturalScrollingEnabled = true
    @Published var lastErrorText: String?
    @Published var settingsTab: SettingsTab = .status

    // MARK: Published settings

    @Published var voiceRemapEnabled: Bool {
        didSet {
            defaults.set(voiceRemapEnabled, forKey: Keys.voiceEnabled)
            if !voiceRemapEnabled, oldValue {
                releaseVoiceKey(reason: "remapping disabled")
                voiceDetector = VoiceKeyDetector()
            }
        }
    }

    @Published var voiceMapping: KeyChord {
        didSet {
            persistMapping()
            if self.activeVoiceChord != nil, oldValue != voiceMapping {
                releaseVoiceKey(reason: "mapping changed")
            }
        }
    }

    @Published var voiceRepeatEnabled: Bool {
        didSet {
            defaults.set(voiceRepeatEnabled, forKey: Keys.voiceRepeat)
            if !voiceRepeatEnabled { stopVoiceRepeat() }
        }
    }

    @Published var touchpadEnabled: Bool {
        didSet {
            defaults.set(touchpadEnabled, forKey: Keys.touchpadEnabled)
            if !touchpadEnabled, oldValue {
                let now = ProcessInfo.processInfo.systemUptime
                let releaseEvents = engine.reset(at: now)
                dispatchTouchEvents(releaseEvents)
                cancelThreeFingerDrag(at: now)
                cancelMultiTouchGesture(at: now)
                pointerPoster.releaseAll()
                scrollResidualX = 0
                scrollResidualY = 0
                lastMoveTimestamp = 0
            }
        }
    }

    @Published var pointerSpeed: Double {
        didSet { defaults.set(pointerSpeed, forKey: Keys.pointerSpeed) }
    }

    @Published var scrollSpeed: Double {
        didSet { defaults.set(scrollSpeed, forKey: Keys.scrollSpeed) }
    }

    @Published var tapToClick: Bool {
        didSet {
            defaults.set(tapToClick, forKey: Keys.tapToClick)
            applyTouchpadConfiguration()
        }
    }

    @Published var scrollEnabled: Bool {
        didSet {
            defaults.set(scrollEnabled, forKey: Keys.scrollEnabled)
            applyTouchpadConfiguration()
        }
    }

    @Published var threeFingerGesturesEnabled: Bool {
        didSet {
            defaults.set(threeFingerGesturesEnabled, forKey: Keys.threeFingerGestures)
            self.multiTouchEngine.configuration.threeFingerGesturesEnabled = threeFingerGesturesEnabled
            if threeFingerGesturesEnabled, threeFingerDragEnabled {
                threeFingerDragEnabled = false
            }
            if oldValue, !threeFingerGesturesEnabled {
                cancelMultiTouchGesture(at: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    @Published var threeFingerDragEnabled: Bool {
        didSet {
            defaults.set(threeFingerDragEnabled, forKey: Keys.threeFingerDrag)
            dragEngine.configuration.isEnabled = threeFingerDragEnabled
            if threeFingerDragEnabled {
                if threeFingerGesturesEnabled {
                    threeFingerGesturesEnabled = false
                }
                cancelMultiTouchGesture(at: ProcessInfo.processInfo.systemUptime)
            } else if oldValue {
                cancelThreeFingerDrag(at: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    @Published var fourFingerGesturesEnabled: Bool {
        didSet {
            defaults.set(fourFingerGesturesEnabled, forKey: Keys.fourFingerGestures)
            self.multiTouchEngine.configuration.fourFingerGesturesEnabled = fourFingerGesturesEnabled
            if oldValue, !fourFingerGesturesEnabled {
                cancelMultiTouchGesture(at: ProcessInfo.processInfo.systemUptime)
            }
        }
    }

    @Published var touchscreenEnabled: Bool {
        didSet {
            defaults.set(touchscreenEnabled, forKey: Keys.touchscreenEnabled)
            touchManager.postMouseEvents = touchscreenEnabled
            if touchscreenEnabled {
                if inputMonitoringGranted { startTouchscreenManager() }
            } else {
                stopTouchscreenManager()
            }
        }
    }

    @Published var touchscreenDisplayID: UInt32 {
        didSet {
            defaults.set(Int(touchscreenDisplayID), forKey: Keys.touchscreenDisplayID)
            refreshTouchscreenDisplays()
        }
    }

    @Published var touchscreenDeviceName: String?
    @Published var touchscreenHIDOpenFailed = false
    @Published var touchscreenDisplayOptions: [TouchscreenDisplayOption] = []

    @Published var touchscreenKeyboardEnabled: Bool {
        didSet {
            defaults.set(touchscreenKeyboardEnabled, forKey: Keys.touchscreenKeyboardEnabled)
            touchManager.fourFingerSwipeUpKeyboardEnabled = touchscreenKeyboardEnabled
            if !touchscreenKeyboardEnabled {
                hideFloatingKeyboard()
            }
        }
    }

    @Published var reverseScroll: Bool {
        didSet { defaults.set(reverseScroll, forKey: Keys.reverseScroll) }
    }

    /// High-frequency trace logging; session-only and off by default.
    @Published var diagnosticsLoggingEnabled: Bool {
        didSet {
            DriverLog.shared.setDiagnosticsEnabled(diagnosticsLoggingEnabled)
            DriverLog.shared.info("detailed diagnostics: \(diagnosticsLoggingEnabled ? "enabled" : "disabled")")
        }
    }

    /// Raw HID report logging, filtered and redacted by `HIDLogPolicy`;
    /// session-only and off by default.
    @Published var rawHIDReportsEnabled: Bool {
        didSet {
            DriverLog.shared.setRawReportsEnabled(rawHIDReportsEnabled)
            DriverLog.shared.info("raw HID reports: \(rawHIDReportsEnabled ? "enabled" : "disabled")")
        }
    }

    @Published private(set) var logSnapshot = DriverLog.shared.snapshot()
    @Published var showClearLogsConfirmation = false

    @Published var loginItemEnabled = false
    @Published var loginItemError: String?

    // MARK: Private state

    private let defaults = UserDefaults.standard
    private let hid = HIDController()
    let voicePoster = KeyEventPoster()
    let pointerPoster = PointerEventPoster()
    let systemGesturePoster = SystemGesturePoster()
    let touchManager = TUCTouchInputManager()
    var floatingKeyboard: FloatingKeyboardPanel?
    let audio = VirtualAudioRouter()
    private var cancellables = Set<AnyCancellable>()
    var engine: TouchpadEngine
    var multiTouchEngine: MultiTouchGestureEngine
    var dragEngine: ThreeFingerDragEngine
    var frameAssembler = TouchpadFrameAssembler()
    var voiceDetector = VoiceKeyDetector()
    var dragOwnsLeftButton = false
    var suppressTouchpadPointer = false
    var suppressPointerUntil: TimeInterval = 0
    var suppressSystemGesturesUntilBelowThree = false
    var touchscreenScreens: [TUCScreen] = []
    var selectedTouchscreen: TUCScreen?
    var touchscreenManagerStarted = false
    var touchscreenReportCount = 0
    private var screenParametersObserver: NSObjectProtocol?

    var activeVoiceChord: KeyChord?
    var voiceRepeatTimer: Timer?

    private var tickTimer: Timer?
    private var pollTimer: Timer?
    private var nextHIDRetry: TimeInterval = 0
    private var lastStartFailure: IOReturn = 0

    var lastMoveTimestamp: TimeInterval = 0
    var scrollResidualX = 0.0
    var scrollResidualY = 0.0

    // Tuned against the TNT Go's 2751 x 1771 logical touchpad surface.
    let baseMoveGain = 0.50
    let baseScrollGain = 2.2

    private enum Keys {
        static let voiceEnabled = "tntgo.voiceEnabled"
        static let voiceMapping = "tntgo.voiceMapping"
        static let voiceRepeat = "tntgo.voiceRepeat"
        static let touchpadEnabled = "tntgo.touchpadEnabled"
        static let pointerSpeed = "tntgo.pointerSpeed"
        static let scrollSpeed = "tntgo.scrollSpeed"
        static let tapToClick = "tntgo.tapToClick"
        static let scrollEnabled = "tntgo.scrollEnabled"
        static let reverseScroll = "tntgo.reverseScroll"
        static let threeFingerGestures = "tntgo.threeFingerGestures"
        static let threeFingerDrag = "tntgo.threeFingerDrag"
        static let fourFingerGestures = "tntgo.fourFingerGestures"
        static let touchscreenEnabled = "tntgo.touchscreenEnabled"
        static let touchscreenDisplayID = "tntgo.touchscreenDisplayID"
        static let touchscreenKeyboardEnabled = "tntgo.touchscreenKeyboardEnabled"
        static let legacyDebugRawReports = "debugRawReports"
        static let lastPromptVersion = "tntgo.lastPermissionPromptVersion"
    }

    /// Matches the Mac's own trackpad preference so the TNT Go starts with the
    /// same three-finger choice as the built-in trackpad on first launch.
    static func systemThreeFingerDragEnabled() -> Bool {
        let domains = [
            "com.apple.AppleMultitouchTrackpad",
            "com.apple.driver.AppleBluetoothMultitouch.trackpad",
        ]
        for domain in domains {
            if let preferences = UserDefaults(suiteName: domain),
               let enabled = preferences.object(forKey: "TrackpadThreeFingerDrag") as? Bool {
                return enabled
            }
        }
        return false
    }

    override init() {
        let d = UserDefaults.standard
        voiceRemapEnabled = d.object(forKey: Keys.voiceEnabled) as? Bool ?? true
        if let data = d.data(forKey: Keys.voiceMapping),
           let saved = try? JSONDecoder().decode(KeyChord.self, from: data) {
            voiceMapping = saved
        } else {
            voiceMapping = .f15
        }
        voiceRepeatEnabled = d.object(forKey: Keys.voiceRepeat) as? Bool ?? true
        touchpadEnabled = d.object(forKey: Keys.touchpadEnabled) as? Bool ?? true
        pointerSpeed = d.object(forKey: Keys.pointerSpeed) as? Double ?? 1.0
        scrollSpeed = d.object(forKey: Keys.scrollSpeed) as? Double ?? 1.0
        let tap = d.object(forKey: Keys.tapToClick) as? Bool ?? true
        let scroll = d.object(forKey: Keys.scrollEnabled) as? Bool ?? true
        let savedThreeSwipe = d.object(forKey: Keys.threeFingerGestures) as? Bool
        let savedThreeDrag = d.object(forKey: Keys.threeFingerDrag) as? Bool
        let systemDrag = Self.systemThreeFingerDragEnabled()
        let threeDrag: Bool
        let threeSwipe: Bool
        if let savedThreeDrag {
            threeDrag = savedThreeDrag
            threeSwipe = threeDrag ? false : (savedThreeSwipe ?? true)
        } else if let savedThreeSwipe {
            threeSwipe = savedThreeSwipe
            threeDrag = savedThreeSwipe ? false : systemDrag
        } else {
            // First run of the three-finger drag build: follow the same
            // choice as the Mac's own trackpad preferences.
            threeDrag = systemDrag
            threeSwipe = systemDrag ? false : true
        }
        let fourFinger = d.object(forKey: Keys.fourFingerGestures) as? Bool ?? true
        let touchscreen = d.object(forKey: Keys.touchscreenEnabled) as? Bool ?? true
        let touchscreenDisplay = UInt32(clamping: d.integer(forKey: Keys.touchscreenDisplayID))
        let touchscreenKeyboard = d.object(forKey: Keys.touchscreenKeyboardEnabled) as? Bool ?? true
        tapToClick = tap
        scrollEnabled = scroll
        reverseScroll = d.object(forKey: Keys.reverseScroll) as? Bool ?? false
        threeFingerGesturesEnabled = threeSwipe
        threeFingerDragEnabled = threeDrag
        fourFingerGesturesEnabled = fourFinger
        touchscreenEnabled = touchscreen
        touchscreenDisplayID = touchscreenDisplay
        touchscreenKeyboardEnabled = touchscreenKeyboard
        // Migrate the old persistent raw-log flag into session-only opt-ins.
        let legacyDiagnostics = d.bool(forKey: Keys.legacyDebugRawReports)
        d.removeObject(forKey: Keys.legacyDebugRawReports)
        if legacyDiagnostics {
            DriverLog.shared.setDiagnosticsEnabled(true)
            DriverLog.shared.setRawReportsEnabled(true)
        }
        diagnosticsLoggingEnabled = DriverLog.shared.diagnosticsEnabled
        rawHIDReportsEnabled = DriverLog.shared.rawReportsEnabled
        engine = TouchpadEngine(configuration: TouchpadConfiguration(
            tapToClick: tap,
            scrollEnabled: scroll
        ))
        multiTouchEngine = MultiTouchGestureEngine(configuration: MultiTouchGestureConfiguration(
            threeFingerGesturesEnabled: threeSwipe,
            fourFingerGesturesEnabled: fourFinger
        ))
        dragEngine = ThreeFingerDragEngine(configuration: ThreeFingerDragConfiguration(
            isEnabled: threeDrag
        ))

        super.init()

        configureTouchscreenManager()
        refreshTouchscreenDisplays()
        audio.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)

        hid.onReport = { [weak self] reportID, bytes in
            self?.handleReport(callbackID: reportID, bytes: bytes)
        }
        hid.onLinkChange = { [weak self] state, message in
            self?.hidLinkChanged(state, message: message)
        }
    }

    // MARK: - Lifecycle

    func start() {
        installTimers()
        refreshLoginItemStatus()
        refreshTouchscreenDisplays()
        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshTouchscreenDisplays()
        }
        refreshSystemState()

        // Put the app into the Input Monitoring / Accessibility lists and show
        // the normal macOS prompts once per version. Never prompt in a loop.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        let prompted = defaults.string(forKey: Keys.lastPromptVersion)
        if (!inputMonitoringGranted || !accessibilityGranted), prompted != version {
            defaults.set(version, forKey: Keys.lastPromptVersion)
            requestPermissions()
        }
        DriverLog.shared.info(
            "started bundle=\(Bundle.main.bundleIdentifier ?? "nil") version=\(version) "
                + "inputMonitoring=\(inputMonitoringGranted) accessibility=\(accessibilityGranted)"
        )
        DriverLog.shared.info(
            "three-finger mode: drag=\(threeFingerDragEnabled) swipe=\(threeFingerGesturesEnabled) "
                + "fourFinger=\(fourFingerGesturesEnabled)"
        )
    }

    func shutdown() {
        audio.shutdown()
        stopTouchscreenManager()
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
        }
        tickTimer?.invalidate()
        tickTimer = nil
        pollTimer?.invalidate()
        pollTimer = nil
        releaseVoiceKey(reason: "shutdown")
        let now = ProcessInfo.processInfo.systemUptime
        let events = engine.reset(at: now)
        dispatchTouchEvents(events)
        cancelThreeFingerDrag(at: now)
        cancelMultiTouchGesture(at: now)
        pointerPoster.releaseAll()
        hid.stop()
        DriverLog.shared.info("shutdown")
    }

    private func installTimers() {
        let tick = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            self?.touchpadTick()
        }
        RunLoop.main.add(tick, forMode: .common)
        tickTimer = tick

        let poll = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshSystemState()
        }
        RunLoop.main.add(poll, forMode: .common)
        pollTimer = poll
    }

    // MARK: - Permissions and HID link

    func requestPermissions() {
        if !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        if !AXIsProcessTrusted() {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
        }
        refreshSystemState()
    }

    func refreshNow() {
        refreshSystemState()
        refreshLoginItemStatus()
    }

    var diagnosticsForcedByEnvironment: Bool {
        DriverLog.shared.isDiagnosticsForcedByEnvironment
    }

    var rawReportsForcedByEnvironment: Bool {
        DriverLog.shared.isRawReportsForcedByEnvironment
    }

    func refreshLogSnapshot() {
        let snapshot = DriverLog.shared.snapshot()
        if snapshot != logSnapshot { logSnapshot = snapshot }
    }

    func clearLogs() {
        DriverLog.shared.clear { [weak self] in self?.refreshLogSnapshot() }
    }

    func openLogLocation() {
        let url = FileManager.default.fileExists(atPath: DriverLog.shared.fileURL.path)
            ? DriverLog.shared.fileURL
            : DriverLog.shared.directoryURL
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openInputMonitoringSettings() {
        openPrivacyPane(anchor: "Privacy_ListenEvent")
    }

    func openAccessibilitySettings() {
        openPrivacyPane(anchor: "Privacy_Accessibility")
    }

    private func openPrivacyPane(anchor: String) {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)",
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)",
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func refreshSystemState() {
        let now = ProcessInfo.processInfo.systemUptime
        audio.refresh()
        refreshLogSnapshot()

        let inputMonitoring = CGPreflightListenEventAccess()
        if inputMonitoring != inputMonitoringGranted {
            inputMonitoringGranted = inputMonitoring
            DriverLog.shared.info("Input Monitoring permission -> \(inputMonitoring)")
        }

        let accessibility = AXIsProcessTrusted()
        if accessibility != accessibilityGranted {
            accessibilityGranted = accessibility
            DriverLog.shared.info("Accessibility permission -> \(accessibility)")
            if !accessibility { releaseVoiceKey(reason: "accessibility revoked") }
        }

        let natural = (UserDefaults.standard.object(forKey: "com.apple.swipescrolldirection") as? Bool) ?? true
        if natural != naturalScrollingEnabled { naturalScrollingEnabled = natural }

        guard inputMonitoringGranted else {
            if touchscreenManagerStarted { stopTouchscreenManager() }
            if hid.isOpen { hid.stop() }
            connectionState = .waitingForPermission
            nextHIDRetry = 0
            return
        }

        if !hid.isOpen, now >= nextHIDRetry {
            startHID()
        }

        if touchscreenEnabled {
            if !touchscreenManagerStarted { startTouchscreenManager() }
            let failed = touchManager.hidManagerOpenFailed
            if failed != touchscreenHIDOpenFailed {
                touchscreenHIDOpenFailed = failed
                if failed {
                    DriverLog.shared.error("touchscreen HID manager could not open (Input Monitoring?)")
                }
            }
        } else if touchscreenManagerStarted {
            stopTouchscreenManager()
        }
    }

    private func startHID() {
        let result = hid.start()
        let now = ProcessInfo.processInfo.systemUptime
        guard result == kIOReturnSuccess else {
            nextHIDRetry = now + 2
            if result != lastStartFailure {
                DriverLog.shared.error(String(format: "HID manager start failed: 0x%08x", result))
                lastStartFailure = result
            }
            if result == kIOReturnNotPermitted || result == kIOReturnNotPrivileged {
                if CGPreflightListenEventAccess() {
                    let message = L10n.format(
                        "macOS reports permission granted, but the keyboard interface is still denied (0x%08x). Turn this app off and back on under Input Monitoring, or restart the app.",
                        result
                    )
                    connectionState = .failed(message)
                    lastErrorText = message
                } else {
                    connectionState = .waitingForPermission
                }
            } else {
                let message = L10n.format("Could not start the HID manager (0x%08x). Retrying automatically.", result)
                connectionState = .failed(message)
                lastErrorText = message
            }
            return
        }
        lastStartFailure = 0
        nextHIDRetry = 0
        connectionState = .waitingForDevice
    }

    private func hidLinkChanged(_ state: HIDController.LinkState, message: String?) {
        switch state {
        case .stopped:
            resetInputState()
            connectionState = inputMonitoringGranted ? .waitingForDevice : .waitingForPermission
        case .waitingForDevice:
            resetInputState()
            connectionState = .waitingForDevice
            if let message { lastErrorText = message }
        case .connected:
            resetInputState()
            connectionState = .connected
            lastErrorText = nil
        }
    }

    private func resetInputState() {
        releaseVoiceKey(reason: "device link reset")
        voiceDetector = VoiceKeyDetector()
        let now = ProcessInfo.processInfo.systemUptime
        let events = engine.reset(at: now)
        dispatchTouchEvents(events)
        cancelThreeFingerDrag(at: now)
        cancelMultiTouchGesture(at: now)
        pointerPoster.releaseAll()
        scrollResidualX = 0
        scrollResidualY = 0
        lastMoveTimestamp = 0
    }

    // MARK: - HID reports

    private func handleReport(callbackID: UInt8, bytes: [UInt8]) {
        let reportID = HIDReportPayload.inferredReportID(callbackID: callbackID, bytes: bytes)
        // Raw diagnostics use an explicit allowlist and redact all ordinary
        // keyboard bytes; see HIDLogPolicy for the exact rules.
        if let entry = HIDLogPolicy.rawEntry(reportID: reportID, callbackBytes: bytes) {
            DriverLog.shared.rawReport(entry)
        }
        let now = ProcessInfo.processInfo.systemUptime

        switch reportID {
        case BootKeyboardReport.reportID:
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: bytes,
                expectedPayloadLength: BootKeyboardReport.payloadLength
            ), let report = BootKeyboardReport(payload: payload) else {
                DriverLog.shared.debug("unexpected boot keyboard buffer length \(bytes.count)")
                return
            }
            if let event = voiceDetector.process(bootReport: report, at: now) {
                handleVoiceEvent(event)
            }

        case ConsumerControlReport.reportID:
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: bytes,
                expectedPayloadLength: ConsumerControlReport.payloadLength
            ), let report = ConsumerControlReport(payload: payload), report.usage != 0 else {
                return
            }
            if let event = voiceDetector.process(consumerReport: report, at: now) {
                handleVoiceEvent(event)
            }

        case TouchpadReport.reportID:
            guard touchpadEnabled else { return }
            guard let payload = HIDReportPayload.normalized(
                reportID: reportID,
                callbackBytes: bytes,
                expectedPayloadLength: TouchpadReport.payloadLength
            ), let report = TouchpadReport(payload: payload) else {
                DriverLog.shared.debug("unexpected touchpad buffer length \(bytes.count)")
                return
            }
            dispatchTouchEvents(engine.process(report, at: now))
            if let frame = frameAssembler.append(report, at: now) {
                handleTouchpadFrame(frame)
            }

        default:
            return
        }
    }

    // MARK: - Voice key persistence

    private func persistMapping() {
        if let data = try? JSONEncoder().encode(voiceMapping) {
            defaults.set(data, forKey: Keys.voiceMapping)
        }
    }

    // MARK: - Login item

    func refreshLoginItemStatus() {
        let enabled = SMAppService.mainApp.status == .enabled
        if loginItemEnabled != enabled { loginItemEnabled = enabled }
    }

    func setLoginItemEnabled(_ enabled: Bool) {
        loginItemError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            DriverLog.shared.info("login item -> \(enabled)")
        } catch {
            loginItemError = error.localizedDescription
            DriverLog.shared.error("login item update failed: \(error.localizedDescription)")
        }
        refreshLoginItemStatus()
    }
}

// MARK: - TNT Go screen touch (TouchMyMac core)
