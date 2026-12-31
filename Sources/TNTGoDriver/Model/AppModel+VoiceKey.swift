// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import TNTGoCore

extension AppModel {
    // MARK: - Voice key mapping

    func handleVoiceEvent(_ event: VoiceKeyEvent) {
        switch event.edge {
        case .down:
            guard voiceRemapEnabled else {
                DriverLog.shared.debug("voice key down ignored (remapping disabled)")
                return
            }
            guard accessibilityGranted else {
                let message = L10n.format(
                    "Accessibility permission is required before the voice key can send %@.",
                    voiceMapping.displayName
                )
                if lastErrorText != message { DriverLog.shared.error(message) }
                lastErrorText = message
                return
            }
            releaseVoiceKey(reason: "new press")
            activeVoiceChord = voiceMapping
            let sent = voicePoster.keyDown(voiceMapping, isRepeat: false)
            DriverLog.shared.info("voice key down -> \(voiceMapping.displayName) posted=\(sent)")
            scheduleVoiceRepeat()

        case .up:
            releaseVoiceKey(reason: "physical release")
        }
    }

    func releaseVoiceKey(reason: String) {
        stopVoiceRepeat()
        guard let chord = activeVoiceChord else { return }
        activeVoiceChord = nil
        let sent = voicePoster.keyUp(chord)
        DriverLog.shared.info("voice key up -> \(chord.displayName) posted=\(sent) (\(reason))")
    }

    func scheduleVoiceRepeat() {
        stopVoiceRepeat()
        guard voiceRepeatEnabled, activeVoiceChord != nil else { return }
        let delay = Timer(timeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.beginVoiceRepeat()
        }
        RunLoop.main.add(delay, forMode: .common)
        voiceRepeatTimer = delay
    }

    func beginVoiceRepeat() {
        guard activeVoiceChord != nil, voiceRepeatEnabled, accessibilityGranted else { return }
        let timer = Timer(timeInterval: 1.0 / 12.0, repeats: true) { [weak self] _ in
            guard let self, let chord = self.activeVoiceChord, self.accessibilityGranted else { return }
            _ = self.voicePoster.keyDown(chord, isRepeat: true)
        }
        RunLoop.main.add(timer, forMode: .common)
        voiceRepeatTimer = timer
    }

    func stopVoiceRepeat() {
        voiceRepeatTimer?.invalidate()
        voiceRepeatTimer = nil
    }

}
