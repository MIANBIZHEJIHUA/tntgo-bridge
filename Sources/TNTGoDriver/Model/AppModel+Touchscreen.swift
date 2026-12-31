// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Foundation
import TouchMyMacCore

extension AppModel {
    func configureTouchscreenManager() {
        touchManager.delegate = self
        touchManager.doubleClickTolerance = 8
        touchManager.holdDuration = 0.4
        touchManager.errorResistance = 4
        touchManager.ignoreOriginTouches = true
        touchManager.scrollInertiaEnabled = true
        touchManager.hidesCursorWhileScrolling = true
        touchManager.scrollInertiaDecelerationPerFrame = 0.92
        touchManager.scrollInertiaVelocityMultiplier = 1.0
        touchManager.scrollSpeedMultiplier = 1.0
        touchManager.pinchZoomSpeed = 1.5
        touchManager.threeFingerSwipeEnabled = true
        touchManager.threeFingerSwipeSpacesEnabled = true
        touchManager.dragsControlsDirectly = true
        touchManager.assistsSmallTargets = true
        touchManager.fourFingerSwipeUpKeyboardEnabled = touchscreenKeyboardEnabled
        touchManager.fiveFingerHoldShortcutSpec = ""
        touchManager.fourFingerSwipeLeftSequenceSpec = ""
        touchManager.postMouseEvents = touchscreenEnabled
    }

    func startTouchscreenManager() {
        guard !touchscreenManagerStarted else { return }
        touchscreenManagerStarted = true
        touchscreenReportCount = 0
        touchManager.postMouseEvents = touchscreenEnabled
        touchManager.start()
        touchscreenHIDOpenFailed = touchManager.hidManagerOpenFailed
        DriverLog.shared.info("touchscreen manager started enabled=\(touchscreenEnabled)")
    }

    func stopTouchscreenManager() {
        guard touchscreenManagerStarted else { return }
        hideFloatingKeyboard()
        touchManager.postMouseEvents = false
        touchManager.stop()
        let utils = TUCCursorUtilities.sharedInstance()
        utils.stopDraggingCursor()
        utils.stopMagnifying()
        utils.endScrollGesture()
        utils.endHeldShortcut()
        touchscreenManagerStarted = false
        touchscreenDeviceName = nil
        touchscreenHIDOpenFailed = false
        DriverLog.shared.info("touchscreen manager stopped")
    }

    func showFloatingKeyboard() {
        if floatingKeyboard == nil {
            floatingKeyboard = FloatingKeyboardPanel(model: self)
        }
        floatingKeyboard?.makeVisible()
    }

    func hideFloatingKeyboard() {
        floatingKeyboard?.orderOut(nil)
    }

    func refreshTouchscreenDisplays() {
        let screens = (TUCScreen.allScreens() as? [TUCScreen]) ?? []
        touchscreenScreens = screens
        let options = screens.map {
            TouchscreenDisplayOption(id: UInt32($0.id), name: $0.name, isBuiltin: $0.isBuiltin)
        }
        if options != touchscreenDisplayOptions {
            touchscreenDisplayOptions = options
        }
        if touchscreenDisplayID != 0,
           let selected = screens.first(where: { UInt32($0.id) == touchscreenDisplayID }) {
            selectedTouchscreen = selected
        } else if let external = screens.last(where: { !$0.isBuiltin }) {
            selectedTouchscreen = external
        } else {
            selectedTouchscreen = screens.last
        }
    }


}

extension AppModel: TUCTouchDelegate {
    func touchesDidChange() {}

    func inputDiagnosticsDidChange() {
        if touchscreenReportCount == 0 {
            DriverLog.shared.info("touchscreen input reports started")
        }
        touchscreenReportCount += 1
    }

    func touchscreenDidConnect() {
        let name = touchManager.connectedTouchscreenName ?? "Smartisan TNT go"
        touchscreenDeviceName = name
        refreshTouchscreenDisplays()
        DriverLog.shared.info("touchscreen connected: \(name)")
    }

    func touchscreenDidDisconnect() {
        hideFloatingKeyboard()
        touchscreenDeviceName = nil
        DriverLog.shared.info("touchscreen disconnected")
    }

    func touchscreen() -> TUCScreen? {
        if selectedTouchscreen == nil { refreshTouchscreenDisplays() }
        return selectedTouchscreen
    }

    func action(for gesture: TUCCursorGesture) -> TUCCursorAction {
        switch gesture {
        case .TUCCursorGestureTouchDown: return .move
        case .TUCCursorGestureTap: return .click
        case .TUCCursorGestureLongPress: return .click
        case .TUCCursorGestureDrag: return .scroll
        case .TUCCursorGestureHoldAndDrag: return .drag
        case .TUCCursorGestureTapSecondFinger: return .secondaryClick
        case .TUCCursorGestureTwoFingerDrag: return .scroll
        case .TUCCursorGesturePinch: return .magnify
        case .TUCCursorGestureThreeFingerSwipeUp: return .missionControl
        case .TUCCursorGestureThreeFingerSwipeLeft: return .switchToRightSpace
        case .TUCCursorGestureThreeFingerSwipeRight: return .switchToLeftSpace
        case .TUCCursorGestureFourFingerSwipeUp:
            return touchscreenKeyboardEnabled ? .floatingKeyboard : .none
        case .TUCCursorGestureFourFingerSwipeDown:
            return touchscreenKeyboardEnabled ? .hideFloatingKeyboard : .none
        default: return .none
        }
    }

    func performCustomAction(_ action: TUCCursorAction) {
        switch action {
        case .floatingKeyboard:
            showFloatingKeyboard()
        case .hideFloatingKeyboard:
            hideFloatingKeyboard()
        default:
            break
        }
    }

    func shouldClaimTouch(_ touchID: UUID, atScreenLocation location: CGPoint) -> Bool {
        guard let keyboard = floatingKeyboard, keyboard.isVisible else { return false }
        return keyboard.keyboardView.beginTouch(touchID, atScreenLocation: location)
    }

    func claimedTouchDidEnd(_ touchID: UUID) {
        floatingKeyboard?.keyboardView.endTouch(touchID)
    }

    func claimedTouchDidMove(_ touchID: UUID, toScreenLocation location: CGPoint) {
        floatingKeyboard?.keyboardView.moveTouch(touchID, toScreenLocation: location)
    }

    func claimedTouchesDidBecomeGesture() {
        floatingKeyboard?.keyboardView.cancelForGesture()
    }

    func touchDidBeginLongPress(atScreenLocation location: CGPoint) {}

    func touchLongPressDidMove(toScreenLocation location: CGPoint) {}

    func touchDidEndLongPress() {}
}
