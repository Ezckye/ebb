// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import CoreAudio

/// One app that owns audio processes. Helpers, such as a browser's, count as the app.
struct AudioApp {
    let id: String
    let app: NSRunningApplication
    var objects: [AudioObjectID] = []
    var playing: [AudioObjectID] = []
}

enum AudioApps {
    /// The app macOS itself holds responsible for a process, as in privacy prompts.
    /// This call is not in Apple's public headers, so Ebb does without it if it disappears.
    private static let responsible: (@convention(c) (pid_t) -> pid_t)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (pid_t) -> pid_t).self)
    }()

    static func current() -> [String: AudioApp] {
        var result: [String: AudioApp] = [:]
        let own = ProcessInfo.processInfo.processIdentifier
        for object in AudioObjectID.system.ids(kAudioHardwarePropertyProcessObjectList) {
            guard let pid = object.value(kAudioProcessPropertyPID, pid_t(-1)), pid > 0, pid != own else { continue }
            let owner = responsible?(pid) ?? pid
            guard let app = NSRunningApplication(processIdentifier: owner > 0 ? owner : pid) ?? NSRunningApplication(processIdentifier: pid),
                  let id = app.bundleIdentifier, app.activationPolicy != .prohibited, app.processIdentifier != own else { continue }
            var entry = result[id] ?? AudioApp(id: id, app: app)
            entry.objects.append(object)
            if object.flag(kAudioProcessPropertyIsRunningOutput) { entry.playing.append(object) }
            result[id] = entry
        }
        return result
    }
}
