// SPDX-License-Identifier: GPL-3.0-only
import Combine
import CoreAudio
import Foundation
import TNTGoAudio

/// Routes playback through the source-built "TNT Go 音量" virtual output so
/// macOS's system volume, media keys and app volume sliders have real effect.
///
/// The HAL plug-in applies gain/mute to the mixed PCM and publishes it through
/// a local shared ring. This class consumes that ring with a HAL output
/// AudioUnit bound to the physical TNT Go USB speaker.
final class VirtualAudioRouter: ObservableObject {
    static let virtualDeviceUID = "TNTGoDriverAudio_UID"
    static let driverBundleName = "TNTGoDriverAudio.driver"
    static let driverDirectory = "/Library/Audio/Plug-Ins/HAL"
    static let physicalUIDPrefix = "AppleUSBAudioEngine:deltainno:Smartisan TNT go:"
    static let builtInOutputUID = "BuiltInSpeakerDevice"

    @Published private(set) var driverInstalled = false
    @Published private(set) var virtualDevicePresent = false
    @Published private(set) var physicalSpeakerPresent = false
    @Published private(set) var isRouting = false
    @Published private(set) var volume: Double = 1.0
    @Published private(set) var isMuted = false
    @Published private(set) var volumeAvailable = false
    @Published private(set) var muteAvailable = false
    @Published private(set) var statusMessage = L10n.string("Virtual audio driver not installed")
    @Published private(set) var lastError: String?
    @Published private(set) var installInProgress = false
    @Published private(set) var uninstallInProgress = false
    @Published var showUninstallConfirmation = false
    @Published private(set) var playedFrames: UInt64 = 0
    @Published private(set) var transportDescription = L10n.string("Not Connected")

    private struct DeviceInfo {
        let id: AudioDeviceID
        let uid: String
        let name: String
        let hasOutput: Bool
        let transport: UInt32
    }

    private var ring: OpaquePointer?
    private var output: OpaquePointer?
    private var activeVirtualID: AudioDeviceID?
    private var activePhysicalID: AudioDeviceID?
    private var pendingVolume: Float?
    private var volumeFlushWork: DispatchWorkItem?
    private var lastVolumeWriteAt = Date.distantPast

    var bundledDriverURL: URL? {
        Bundle.main.resourceURL?.appendingPathComponent(Self.driverBundleName, isDirectory: true)
    }

    var installedDriverURL: URL {
        URL(fileURLWithPath: Self.driverDirectory, isDirectory: true)
            .appendingPathComponent(Self.driverBundleName, isDirectory: true)
    }

    var canInstall: Bool {
        guard let url = bundledDriverURL else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    var canActivate: Bool {
        driverInstalled && virtualDevicePresent && physicalSpeakerPresent && !isRouting
            && !installInProgress && !uninstallInProgress
    }

    // MARK: - Device lookup

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](
            repeating: AudioDeviceID(kAudioObjectUnknown),
            count: Int(size) / MemoryLayout<AudioDeviceID>.size
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids
        ) == noErr else { return [] }
        return ids
    }

    private static func allDevices() -> [DeviceInfo] {
        allDeviceIDs().compactMap { id in
            guard let uid = stringProperty(id, kAudioDevicePropertyDeviceUID) else { return nil }
            return DeviceInfo(
                id: id,
                uid: uid,
                name: stringProperty(id, kAudioObjectPropertyName) ?? uid,
                hasOutput: hasOutputStreams(id),
                transport: transportType(id)
            )
        }
    }

    private static func stringProperty(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func transportType(_ id: AudioDeviceID) -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr else { return 0 }
        return value
    }

    private static func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id
        ) == noErr, id != kAudioObjectUnknown else { return nil }
        return id
    }

    private static func setDefaultDevice(_ selector: AudioObjectPropertySelector, _ id: AudioDeviceID) -> OSStatus {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value = id
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &value
        )
    }

    private static func setDefaultOutputs(output: AudioDeviceID?, system: AudioDeviceID?) {
        if let output { _ = setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, output) }
        if let system { _ = setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, system) }
    }

    private static func outputAddress(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
    }

    private static func isSettable(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> Bool {
        var address = outputAddress(selector)
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &address, &settable) == noErr && settable.boolValue
    }

    private static func readVolumeState(_ id: AudioDeviceID) -> (volume: Double?, muted: Bool?, volumeAvailable: Bool, muteAvailable: Bool) {
        var volume: Double?
        var muted: Bool?
        let volumeAvailable = isSettable(id, kAudioDevicePropertyVolumeScalar)
        if volumeAvailable {
            var address = outputAddress(kAudioDevicePropertyVolumeScalar)
            var scalar: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &scalar) == noErr {
                volume = Double(scalar)
            }
        }
        let muteAvailable = isSettable(id, kAudioDevicePropertyMute)
        if muteAvailable {
            var address = outputAddress(kAudioDevicePropertyMute)
            var value: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr {
                muted = value != 0
            }
        }
        return (volume, muted, volumeAvailable, muteAvailable)
    }

    // MARK: - Refresh

    func refresh() {
        guard !installInProgress, !uninstallInProgress else { return }
        let installed = FileManager.default.fileExists(atPath: installedDriverURL.path)
        if installed != driverInstalled { driverInstalled = installed }

        let devices = Self.allDevices()
        let virtual = devices.first { $0.uid == Self.virtualDeviceUID && $0.hasOutput }
        let physical = devices.first { $0.uid.hasPrefix(Self.physicalUIDPrefix) && $0.hasOutput }
        if virtualDevicePresent != (virtual != nil) { virtualDevicePresent = virtual != nil }
        if physicalSpeakerPresent != (physical != nil) { physicalSpeakerPresent = physical != nil }

        if let virtual {
            let state = Self.readVolumeState(virtual.id)
            volumeAvailable = state.volumeAvailable
            muteAvailable = state.muteAvailable
            if let value = state.volume, pendingVolume == nil { volume = value }
            if let muted = state.muted { isMuted = muted }
        } else {
            volumeAvailable = false
            muteAvailable = false
        }

        let defaultOutputID = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)

        if isRouting {
            guard let virtual, let physical else {
                stopRoute(restoreOutput: true)
                lastError = physical == nil
                    ? L10n.string("TNT Go USB speaker not found. Check the connection.")
                    : L10n.string("The virtual audio device is unavailable. Reinstall the driver or restart the app.")
                statusMessage = lastError ?? L10n.string("Software volume is off")
                return
            }
            if defaultOutputID != virtual.id {
                stopRoute(restoreOutput: false)
                lastError = nil
                statusMessage = L10n.string("System output switched to another device; software volume is off")
                return
            }
            if activeVirtualID != virtual.id || activePhysicalID != physical.id {
                stopRoute(restoreOutput: false)
                if !startRoute(virtual: virtual, physical: physical, changeDefault: false),
                   let fallback = Self.fallbackOutputID(from: devices) {
                    _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, fallback)
                    _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, fallback)
                }
                return
            }
            if let output {
                playedFrames = TNTGoAudioOutputFramesPlayed(output)
            }
            if let ring {
                transportDescription = Self.describeTransport(tntgo_audio_ring_transport(ring))
            }
            statusMessage = L10n.string("Software volume is on")
            return
        }

        playedFrames = 0
        if !isRouting, let virtual, defaultOutputID == virtual.id, !installInProgress {
            if let physical {
                _ = startRoute(virtual: virtual, physical: physical, changeDefault: false)
            } else if let fallback = Self.fallbackOutputID(from: devices) {
                _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, fallback)
                _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, fallback)
                lastError = L10n.string("TNT Go USB speaker not found; restored the default output")
                statusMessage = L10n.string("TNT Go USB speaker not found")
            }
            return
        }
        if lastError == nil {
            if !driverInstalled {
                statusMessage = L10n.string("Virtual audio driver not installed")
            } else if !virtualDevicePresent {
                statusMessage = L10n.string("Driver installed, waiting for the virtual audio device to load")
            } else if !physicalSpeakerPresent {
                statusMessage = L10n.string("TNT Go USB speaker not found")
            } else {
                statusMessage = L10n.string("Software volume is not enabled")
            }
        }
    }

    // MARK: - Route

    @discardableResult
    func activate() -> Bool {
        lastError = nil
        guard driverInstalled else {
            lastError = L10n.string("Install the virtual audio driver first")
            return false
        }
        let devices = Self.allDevices()
        guard let virtual = devices.first(where: { $0.uid == Self.virtualDeviceUID && $0.hasOutput }) else {
            lastError = L10n.string("Virtual audio device “TNT Go Volume” not detected. Try again shortly.")
            return false
        }
        guard let physical = devices.first(where: { $0.uid.hasPrefix(Self.physicalUIDPrefix) && $0.hasOutput }) else {
            lastError = L10n.string("TNT Go USB speaker not found. Check the connection.")
            return false
        }
        if isRouting && activeVirtualID == virtual.id && activePhysicalID == physical.id { return true }
        if isRouting { stopRoute(restoreOutput: true) }
        return startRoute(virtual: virtual, physical: physical, changeDefault: true)
    }

    private func startRoute(virtual: DeviceInfo, physical: DeviceInfo, changeDefault: Bool) -> Bool {
        guard let ring = tntgo_audio_ring_attach() else {
            lastError = L10n.string("The virtual audio device has not created its audio channel yet. Try again shortly.")
            return false
        }
        tntgo_audio_ring_seek_to_write_head(ring)
        var outputRef: OpaquePointer?
        let status = TNTGoAudioOutputStart(physical.id, ring, &outputRef)
        guard status == noErr, let outputRef else {
            tntgo_audio_ring_release(ring)
            lastError = L10n.format("Failed to open the TNT Go USB speaker (%@)", Self.hex(status))
            return false
        }

        if changeDefault {
            let previousOutput = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
            let previousSystem = Self.defaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice)
            let firstStatus = Self.setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, virtual.id)
            let secondStatus = Self.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, virtual.id)
            if firstStatus != noErr || secondStatus != noErr {
                Self.setDefaultOutputs(output: previousOutput, system: previousSystem)
                TNTGoAudioOutputStop(outputRef)
                tntgo_audio_ring_release(ring)
                let failed = firstStatus != noErr ? firstStatus : secondStatus
                lastError = L10n.format("Failed to switch system output to the virtual audio device (%@)", Self.hex(failed))
                return false
            }
        }

        self.ring = ring
        self.output = outputRef
        activeVirtualID = virtual.id
        activePhysicalID = physical.id
        isRouting = true
        playedFrames = 0
        transportDescription = Self.describeTransport(tntgo_audio_ring_transport(ring))
        statusMessage = L10n.string("Software volume is on")
        lastError = nil
        let state = Self.readVolumeState(virtual.id)
        volumeAvailable = state.volumeAvailable
        muteAvailable = state.muteAvailable
        if let value = state.volume { volume = value }
        if let muted = state.muted { isMuted = muted }
        return true
    }

    private func stopRoute(restoreOutput: Bool) {
        let virtualID = activeVirtualID
        let wasRouting = isRouting
        if let output {
            TNTGoAudioOutputStop(output)
            self.output = nil
        }
        if let ring {
            tntgo_audio_ring_release(ring)
            self.ring = nil
        }
        activeVirtualID = nil
        activePhysicalID = nil
        isRouting = false
        playedFrames = 0
        transportDescription = L10n.string("Not Connected")

        guard restoreOutput, wasRouting, let virtualID else { return }
        let currentDefault = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        guard currentDefault == virtualID else { return }
        let devices = Self.allDevices()
        guard let fallback = Self.fallbackOutputID(from: devices) else { return }
        _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultOutputDevice, fallback)
        _ = Self.setDefaultDevice(kAudioHardwarePropertyDefaultSystemOutputDevice, fallback)
    }

    private static func fallbackOutputID(from devices: [DeviceInfo]) -> AudioDeviceID? {
        if let physical = devices.first(where: { $0.uid.hasPrefix(physicalUIDPrefix) && $0.hasOutput }) {
            return physical.id
        }
        return devices.first {
            $0.hasOutput && ($0.uid == builtInOutputUID
                || ($0.transport == kAudioDeviceTransportTypeBuiltIn && $0.uid.hasPrefix("BuiltIn")))
        }?.id
    }

    func deactivate() {
        guard isRouting else { return }
        volumeFlushWork?.cancel()
        volumeFlushWork = nil
        pendingVolume = nil
        stopRoute(restoreOutput: true)
        lastError = nil
        statusMessage = driverInstalled && virtualDevicePresent
            ? L10n.string("Software volume is not enabled")
            : L10n.string("Software volume is off")
    }

    func shutdown() {
        volumeFlushWork?.cancel()
        volumeFlushWork = nil
        pendingVolume = nil
        if isRouting {
            stopRoute(restoreOutput: true)
        }
    }

    // MARK: - Volume

    func setVolume(_ value: Double) {
        let scalar = Float(min(max(value, 0), 1))
        volume = Double(scalar)
        pendingVolume = scalar
        let now = Date()
        if now.timeIntervalSince(lastVolumeWriteAt) >= 0.02 {
            flushPendingVolume()
        } else if volumeFlushWork == nil {
            let work = DispatchWorkItem { [weak self] in self?.flushPendingVolume() }
            volumeFlushWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: work)
        }
    }

    private func flushPendingVolume() {
        volumeFlushWork?.cancel()
        volumeFlushWork = nil
        guard let value = pendingVolume, let id = activeVirtualID ?? Self.virtualDeviceID() else {
            pendingVolume = nil
            return
        }
        pendingVolume = nil
        var address = Self.outputAddress(kAudioDevicePropertyVolumeScalar)
        var scalar = value
        let status = AudioObjectSetPropertyData(
            id, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar
        )
        if status != noErr {
            lastError = L10n.format("Failed to write the virtual audio device volume (%@)", Self.hex(status))
        } else {
            lastVolumeWriteAt = Date()
            lastError = nil
        }
    }

    func toggleMute() {
        guard let id = activeVirtualID ?? Self.virtualDeviceID() else { return }
        let target: UInt32 = isMuted ? 0 : 1
        var address = Self.outputAddress(kAudioDevicePropertyMute)
        var value = target
        let status = AudioObjectSetPropertyData(
            id, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value
        )
        if status == noErr {
            isMuted = target != 0
            lastError = nil
        } else {
            lastError = L10n.format("Failed to write the virtual audio device mute state (%@)", Self.hex(status))
        }
    }

    private static func virtualDeviceID() -> AudioDeviceID? {
        allDevices().first { $0.uid == virtualDeviceUID && $0.hasOutput }?.id
    }

    // MARK: - Driver install / uninstall

    func install() {
        guard !installInProgress, !uninstallInProgress else { return }
        guard let bundled = bundledDriverURL, FileManager.default.fileExists(atPath: bundled.path) else {
            lastError = L10n.string("The app is missing the bundled virtual audio driver. Rebuild the app.")
            return
        }
        if isRouting { deactivate() }
        installInProgress = true
        lastError = nil
        statusMessage = L10n.string("Installing the virtual audio driver…")
        let destination = installedDriverURL.path
        let commands = [
            "/bin/mkdir -p \(Self.shellQuote(Self.driverDirectory))",
            "/bin/rm -rf \(Self.shellQuote(destination))",
            "/usr/bin/ditto \(Self.shellQuote(bundled.path)) \(Self.shellQuote(destination))",
            "/usr/sbin/chown -R root:wheel \(Self.shellQuote(destination))",
            "/usr/bin/killall coreaudiod",
        ]
        let script = Self.authorizedAppleScript(commands)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let error = Self.runOsascript(script)
            DispatchQueue.main.async {
                guard let self else { return }
                self.installInProgress = false
                if let error {
                    self.lastError = error
                    self.statusMessage = L10n.string("Virtual audio driver installation did not complete")
                } else {
                    self.lastError = nil
                    self.driverInstalled = FileManager.default.fileExists(atPath: self.installedDriverURL.path)
                    self.statusMessage = L10n.string("Virtual audio driver installed. Waiting for the system to load it…")
                    self.refresh()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                        self?.refresh()
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) { [weak self] in
                        self?.refresh()
                    }
                }
            }
        }
    }

    func uninstall() {
        guard !installInProgress, !uninstallInProgress else { return }
        if isRouting { deactivate() }
        uninstallInProgress = true
        lastError = nil
        statusMessage = L10n.string("Uninstalling the virtual audio driver…")
        let destination = installedDriverURL.path
        let commands = [
            "/bin/rm -rf \(Self.shellQuote(destination))",
            "/usr/bin/killall coreaudiod",
        ]
        let script = Self.authorizedAppleScript(commands)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let error = Self.runOsascript(script)
            DispatchQueue.main.async {
                guard let self else { return }
                self.uninstallInProgress = false
                if let error {
                    self.lastError = error
                    self.statusMessage = L10n.string("Virtual audio driver removal did not complete")
                } else {
                    self.lastError = nil
                    self.driverInstalled = FileManager.default.fileExists(atPath: self.installedDriverURL.path)
                    self.virtualDevicePresent = false
                    self.statusMessage = L10n.string("Virtual audio driver removed")
                    self.refresh()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                        self?.refresh()
                    }
                }
            }
        }
    }

    private static func runOsascript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let errorPipe = Pipe()
        process.standardError = errorPipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if process.terminationStatus == 0 { return nil }
            return (message?.isEmpty ?? true)
                ? L10n.string("Operation cancelled or administrator authorization was not granted")
                : message
        } catch {
            return error.localizedDescription
        }
    }

    private static func authorizedAppleScript(_ commands: [String]) -> String {
        let command = commands.joined(separator: " && ")
        let escaped = command
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func hex(_ status: OSStatus) -> String {
        "0x\(String(UInt32(bitPattern: status), radix: 16))"
    }

    private static func describeTransport(_ transport: UInt32) -> String {
        switch transport {
        case UInt32(TNTGO_AUDIO_RING_TRANSPORT_SHM): return L10n.string("Shared memory")
        case UInt32(TNTGO_AUDIO_RING_TRANSPORT_FILE): return L10n.string("Shared file")
        default: return L10n.string("Not Connected")
        }
    }
}
