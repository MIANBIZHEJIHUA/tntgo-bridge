// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import IOKit
import IOKit.hid
import TNTGoCore

/// Owns the IOHIDManager for exactly one HID interface: the TNT Go composite
/// keyboard interface (usage page 0x01 / usage 0x06). Its input reports carry
/// the boot keyboard (1), touchpad (2), consumer keys (9) and mouse fallback.
final class HIDController {
    enum LinkState: Equatable {
        case stopped
        case waitingForDevice
        case connected
    }

    static let vendorID = 0x31CE
    static let productID = 0x5101

    var onReport: ((_ callbackReportID: UInt8, _ bytes: [UInt8]) -> Void)?
    var onLinkChange: ((_ state: LinkState, _ message: String?) -> Void)?

    private(set) var linkState: LinkState = .stopped
    private(set) var isOpen = false

    private var manager: IOHIDManager?
    private var device: IOHIDDevice?
    private var reportBuffer: UnsafeMutableRawPointer?
    private let reportBufferSize = 128

    @discardableResult
    func start() -> IOReturn {
        stop()

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDDeviceUsagePageKey as String: 0x01,
            kIOHIDDeviceUsageKey as String: 0x06,
        ]
        IOHIDManagerSetDeviceMatching(mgr, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { context, _, _, device in
            guard let context else { return }
            Unmanaged<HIDController>.fromOpaque(context).takeUnretainedValue().deviceMatched(device)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { context, _, _, device in
            guard let context else { return }
            Unmanaged<HIDController>.fromOpaque(context).takeUnretainedValue().deviceRemoved(device)
        }, context)

        IOHIDManagerScheduleWithRunLoop(
            mgr,
            CFRunLoopGetMain(),
            CFRunLoopMode.commonModes.rawValue as CFString
        )

        let result = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else {
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, nil, nil)
            IOHIDManagerUnscheduleFromRunLoop(
                mgr,
                CFRunLoopGetMain(),
                CFRunLoopMode.commonModes.rawValue as CFString
            )
            _ = IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            return result
        }

        manager = mgr
        isOpen = true
        linkState = .waitingForDevice
        onLinkChange?(.waitingForDevice, nil)
        return kIOReturnSuccess
    }

    func stop() {
        if let dev = device {
            detachInputReporting(from: dev)
            _ = IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        if let buffer = reportBuffer {
            buffer.deallocate()
            reportBuffer = nil
        }
        device = nil

        if let mgr = manager {
            IOHIDManagerRegisterDeviceMatchingCallback(mgr, nil, nil)
            IOHIDManagerRegisterDeviceRemovalCallback(mgr, nil, nil)
            _ = IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            IOHIDManagerUnscheduleFromRunLoop(
                mgr,
                CFRunLoopGetMain(),
                CFRunLoopMode.commonModes.rawValue as CFString
            )
        }
        manager = nil
        let wasOpen = isOpen
        isOpen = false
        linkState = .stopped
        if wasOpen { onLinkChange?(.stopped, nil) }
    }

    private func deviceMatched(_ dev: IOHIDDevice) {
        guard device == nil else { return }

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: reportBufferSize, alignment: 8)
        memset(buffer, 0, reportBufferSize)
        reportBuffer = buffer

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            dev,
            buffer.assumingMemoryBound(to: UInt8.self),
            reportBufferSize,
            { context, result, _, _, reportID, report, reportLength in
                guard let context, result == kIOReturnSuccess, reportLength > 0 else { return }
                let controller = Unmanaged<HIDController>.fromOpaque(context).takeUnretainedValue()
                controller.inputReport(
                    reportID: UInt8(truncatingIfNeeded: reportID),
                    report: report,
                    length: Int(reportLength)
                )
            },
            context
        )
        IOHIDDeviceScheduleWithRunLoop(
            dev,
            CFRunLoopGetMain(),
            CFRunLoopMode.commonModes.rawValue as CFString
        )
        let openResult = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        if openResult != kIOReturnSuccess {
            DriverLog.shared.error(
                String(format: "IOHIDDeviceOpen keyboard interface failed: 0x%08x", openResult)
            )
            detachInputReporting(from: dev)
            reportBuffer = nil
            buffer.deallocate()
                onLinkChange?(.waitingForDevice, L10n.format("Unable to open keyboard interface (0x%08x)", openResult))
            return
        }

        device = dev
        linkState = .connected
        DriverLog.shared.info("TNT Go keyboard interface connected (level=0x01, usage=0x06)")
        onLinkChange?(.connected, nil)
    }

    private func deviceRemoved(_ dev: IOHIDDevice) {
        guard let current = device, current === dev else { return }
        detachInputReporting(from: dev)
        _ = IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        reportBuffer?.deallocate()
        reportBuffer = nil
        device = nil
        linkState = .waitingForDevice
        DriverLog.shared.info("TNT Go keyboard interface disconnected")
        onLinkChange?(.waitingForDevice, nil)
    }

    private func detachInputReporting(from dev: IOHIDDevice) {
        if let buffer = reportBuffer {
            IOHIDDeviceRegisterInputReportCallback(
                dev,
                buffer.assumingMemoryBound(to: UInt8.self),
                reportBufferSize,
                nil,
                nil
            )
        }
        IOHIDDeviceUnscheduleFromRunLoop(
            dev,
            CFRunLoopGetMain(),
            CFRunLoopMode.commonModes.rawValue as CFString
        )
    }

    private func inputReport(reportID: UInt8, report: UnsafePointer<UInt8>, length: Int) {
        guard length > 0, length <= reportBufferSize else { return }
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        onReport?(reportID, bytes)
    }
}
