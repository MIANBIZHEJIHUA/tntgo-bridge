// SPDX-License-Identifier: GPL-3.0-only
import AppKit

let application = NSApplication.shared
if CommandLine.arguments.contains("--self-test") {
    application.setActivationPolicy(.accessory)
    let selfTest = DriverSelfTest()
    exit(selfTest.run())
}
let appDelegate = AppDelegate()
application.delegate = appDelegate
application.run()
