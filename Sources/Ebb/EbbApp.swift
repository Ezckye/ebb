// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AppKit

@main
enum Main {
    @MainActor private static let delegate = AppDelegate()

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let mixer = Mixer()
    private var notch: NotchController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would both take over the same apps.
        let id = Bundle.main.bundleIdentifier ?? ""
        if NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        ProcessInfo.processInfo.disableSuddenTermination()
        ProcessInfo.processInfo.disableAutomaticTermination("Ebb adjusts sound in the background")
        mixer.outputs.start()
        notch = NotchController(mixer: mixer)
        if UserDefaults.standard.bool(forKey: "introduced") { mixer.start() } else { notch?.open() }
    }

    func applicationWillTerminate(_ notification: Notification) { mixer.stop() }
}
