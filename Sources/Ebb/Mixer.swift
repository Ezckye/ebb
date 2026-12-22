// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import CoreAudio
import EbbCore
import Observation

@MainActor @Observable
final class Mixer {
    enum Access { case unknown, allowed, unheard }
    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        let icon: NSImage
        var playing: Bool
        var speaking: Bool
        var by: String?
    }

    private(set) var rows: [Row] = []
    /// What each app is putting out right now, 0...1, after its gain.
    private(set) var levels: [String: Double] = [:]
    private(set) var volumes: [String: Double]
    /// The app to show beside the notch while it steps back or returns.
    private(set) var ear: (id: String, by: String, gain: Double)?
    private(set) var access = Access.unknown
    private(set) var started = false
    /// Apps Ebb never touches, by the user's choice.
    private(set) var excluded: Set<String>

    var auto: Bool { didSet { store.set(auto, forKey: "auto") } }
    var quiet: Double { didSet { store.set(quiet, forKey: "quiet") } }
    var hold: Double { didSet { store.set(hold, forKey: "hold") } }
    var minimum: Double { didSet { store.set(minimum, forKey: "minimum") } }
    var showsEars: Bool { didSet { store.set(showsEars, forKey: "ears") } }
    /// Leaves the notch to another app and opens from a menu bar icon.
    var inMenuBar: Bool { didSet { store.set(inMenuBar, forKey: "menuBar") } }

    @ObservationIgnored let outputs = Outputs()
    @ObservationIgnored private let store = UserDefaults.standard
    @ObservationIgnored private var order: [String]
    @ObservationIgnored private var ducker = Ducker()
    @ObservationIgnored private var taps: [String: AppTap] = [:]
    @ObservationIgnored private var probe: AppTap?
    @ObservationIgnored private var probeStart = 0.0
    @ObservationIgnored private var seen: [String: (name: String, icon: NSImage)] = [:]
    @ObservationIgnored private var lastPlayed: [String: Double] = [:]
    @ObservationIgnored private var health: [String: (beats: UInt32, stalls: Int, failures: Int, lastSound: Double)] = [:]
    @ObservationIgnored private var failed: Set<String> = []
    @ObservationIgnored private var listeners: [AudioListener] = []
    @ObservationIgnored private var rateListener: AudioListener?
    @ObservationIgnored private var slow: Timer?
    @ObservationIgnored private var fast: Timer?
    @ObservationIgnored private var pendingRebuild: DispatchWorkItem?
    @ObservationIgnored private var lastBy: [String: String] = [:]

    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var settings: Ducker.Settings { .init(quiet: Float(quiet), hold: hold, minimum: minimum) }

    init() {
        let store = UserDefaults.standard
        store.register(defaults: ["auto": true, "quiet": 0.2, "hold": 1.5, "minimum": 0.4, "ears": true])
        auto = store.bool(forKey: "auto")
        quiet = store.double(forKey: "quiet")
        hold = store.double(forKey: "hold")
        minimum = store.double(forKey: "minimum")
        showsEars = store.bool(forKey: "ears")
        inMenuBar = store.bool(forKey: "menuBar")
        order = store.stringArray(forKey: "order") ?? []
        volumes = store.dictionary(forKey: "volumes") as? [String: Double] ?? [:]
        excluded = Set(store.stringArray(forKey: "excluded") ?? [])
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        listeners = [
            AudioListener(.system, kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.outputChanged() },
            AudioListener(.system, kAudioHardwarePropertyProcessObjectList) { [weak self] in self?.poll() },
        ]
        watchRate()
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.outputChanged() }
        }
        // Core Audio does not reliably announce when an app starts or stops playing.
        slow = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        slow?.tolerance = 0.1
        Log.note("started, output \(outputUID ?? "none")")
        poll()
    }

    func stop() {
        slow?.invalidate()
        fast?.invalidate()
        taps.values.forEach { $0.stop() }
        probe?.stop()
        taps = [:]
        probe = nil
    }

    private var outputUID: String? { AudioObjectID.defaultOutput?.string(kAudioDevicePropertyDeviceUID) }

    private func watchRate() {
        rateListener = AudioObjectID.defaultOutput.map { AudioListener($0, kAudioDevicePropertyNominalSampleRate) { [weak self] in self?.outputChanged() } }
    }

    /// Switching headphones sends a burst of changes, so wait for them to settle.
    private func outputChanged() {
        pendingRebuild?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated {
            guard let self else { return }
            Log.note("output is now \(self.outputUID ?? "none")")
            self.watchRate()
            self.failed = []
            self.probe?.stop()
            self.probe = nil
            for id in Array(self.taps.keys) { self.replaceTap(id) }
            self.poll()
        } }
        pendingRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    // MARK: Which apps to hold

    private func poll() {
        let apps = AudioApps.current()
        let time = now
        for (id, app) in apps where !app.playing.isEmpty {
            lastPlayed[id] = time
            if seen[id] == nil { seen[id] = (app.app.localizedName ?? id, app.app.icon ?? NSImage()) }
            let next = Ranking.adding(id, to: order)
            if next != order { setOrder(next) }
        }
        for id in seen.keys where apps[id] == nil {
            // Forget apps that quit; their place and volume stay saved.
            seen[id] = nil
            lastPlayed[id] = nil
        }

        if access == .allowed { hold(apps, time) } else { listen(apps, time) }
        refreshRows(apps)
        setMetering(!taps.isEmpty || probe != nil)
    }

    /// Before muting anything, prove that sound really arrives. Without permission a tap
    /// delivers silence, and taking over an app then would make it go quiet.
    private func listen(_ apps: [String: AudioApp], _ time: Double) {
        if let probe {
            if probe.takePeak() > 0 {
                Log.note("access confirmed")
                probe.stop()
                self.probe = nil
                access = .allowed
                hold(apps, time)
                return
            }
            if time - probeStart > 6 {
                access = .unheard
                probe.stop()
                self.probe = nil
            }
            return
        }
        guard let app = apps.values.first(where: { !$0.playing.isEmpty }), let uid = outputUID else { return }
        let tap = AppTap(objects: app.objects, mode: .listen, startingAt: 0, target: 0)
        do {
            try tap.start(outputUID: uid)
            probe = tap
            probeStart = time
            Log.note("listening to \(app.id) to check access")
        } catch {
            Log.note("access check: \(error)")
        }
    }

    private func hold(_ apps: [String: AudioApp], _ time: Double) {
        for id in Array(taps.keys) {
            let idle = time - (lastPlayed[id] ?? 0) > 8
            if apps[id] == nil || idle || excluded.contains(id) { release(id) }
        }
        for (id, app) in apps where !app.playing.isEmpty && !excluded.contains(id) && !failed.contains(id) {
            if let tap = taps[id] {
                // A browser starts new helpers; rebuild only when one that plays is not covered.
                if !Set(app.playing).isSubset(of: tap.objects) { replaceTap(id, with: app) } else { inspect(id, tap, app, time) }
            } else {
                makeTap(id, app, startingAt: 1)
            }
        }
    }

    private func goal(_ id: String) -> Float {
        let base = Render.gain(position: Float(volumes[id] ?? 1))
        return auto && lastBy[id] != nil ? base * Float(quiet) : base
    }

    private func makeTap(_ id: String, _ app: AudioApp, startingAt gain: Float) {
        guard let uid = outputUID else { return }
        let tap = AppTap(objects: app.objects, mode: .control, startingAt: gain, target: goal(id))
        do {
            try tap.start(outputUID: uid)
            taps[id] = tap
            health[id] = (0, 0, health[id]?.failures ?? 0, now)
            Log.note("holding \(id), \(app.objects.count) process(es)")
        } catch {
            fail(id, "\(error)")
        }
    }

    /// Starts the new tap from silence while the old one fades, so the app is never
    /// heard twice at full level or released at its own volume in between.
    private func replaceTap(_ id: String, with app: AudioApp? = nil) {
        guard let old = taps.removeValue(forKey: id) else { return }
        if let app = app ?? AudioApps.current()[id] { makeTap(id, app, startingAt: 0) }
        old.target = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { old.stop() }
    }

    private func release(_ id: String) {
        taps.removeValue(forKey: id)?.stop()
        ducker.forget(id)
        levels[id] = nil
        Log.note("released \(id)")
    }

    /// Rebuilds a tap whose callback stopped, or that has delivered only exact zeros
    /// for a while. Real programme silence is rebuilt too, which cannot be heard.
    private func inspect(_ id: String, _ tap: AppTap, _ app: AudioApp, _ time: Double) {
        guard var state = health[id] else { return }
        state.stalls = tap.beats == state.beats ? state.stalls + 1 : 0
        state.beats = tap.beats
        health[id] = state
        if state.stalls >= 4 {
            fail(id, "callback stopped")
        } else if time - state.lastSound > 30 {
            health[id]?.lastSound = time
            replaceTap(id, with: app)
        }
    }

    /// Lets the app play by itself rather than risk silence, and tries again a few times.
    private func fail(_ id: String, _ reason: String) {
        let failures = (health[id]?.failures ?? 0) + 1
        Log.note("\(id): \(reason), failure \(failures)")
        release(id)
        health[id] = (0, 0, failures, now)
        if failures >= 3 { failed.insert(id) }
    }

    // MARK: Mixing

    private func setMetering(_ on: Bool) {
        if on, fast == nil {
            let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            timer.tolerance = 0.01
            RunLoop.main.add(timer, forMode: .common) // keeps mixing while a slider is dragged
            fast = timer
        } else if !on, fast != nil {
            fast?.invalidate()
            fast = nil
            if !levels.isEmpty { levels = [:] }
            if ear != nil { ear = nil }
        }
    }

    private func tick() {
        let time = now
        var nextLevels: [String: Double] = [:]
        for (id, tap) in taps {
            let peak = tap.takePeak()
            if peak > 0 { health[id]?.lastSound = time }
            // An app the user has turned all the way down cannot be heard, so it quiets nobody.
            ducker.hear(id, peak: (volumes[id] ?? 1) > 0 ? peak : 0, at: time, settings)
            let shown = Double((min(1, peak) * tap.gain).squareRoot())
            nextLevels[id] = max(shown, (levels[id] ?? 0) * 0.82)
        }
        let by = auto ? ducker.steppingBack(order: order) : [:]
        lastBy = by
        for (id, tap) in taps { tap.target = goal(id) }
        if nextLevels.contains(where: { abs($1 - (levels[$0] ?? 0)) > 0.004 }) || nextLevels.count != levels.count { levels = nextLevels }

        var changed = rows
        for i in changed.indices {
            changed[i].speaking = ducker.isSpeaking(changed[i].id)
            changed[i].by = by[changed[i].id]
        }
        if changed != rows { rows = changed }
        updateEar(by)
    }

    private func updateEar(_ by: [String: String]) {
        func ratio(_ id: String) -> Double {
            let base = Render.gain(position: Float(volumes[id] ?? 1))
            return base > 0 ? Double(min(1, (taps[id]?.gain ?? base) / base)) : 1
        }
        if let id = order.first(where: { by[$0] != nil && ducker.isSpeaking($0) }), let top = by[id] {
            ear = (id, top, ratio(id))
        } else if let current = ear {
            let gain = ratio(current.id)
            ear = gain < 0.97 && taps[current.id] != nil ? (current.id, current.by, gain) : nil
        }
    }

    private func refreshRows(_ apps: [String: AudioApp]) {
        let next = order.compactMap { id -> Row? in
            guard let app = seen[id] else { return nil }
            return Row(id: id, name: app.name, icon: app.icon, playing: !(apps[id]?.playing.isEmpty ?? true),
                       speaking: ducker.isSpeaking(id), by: auto ? lastBy[id] : nil)
        }
        if next != rows { rows = next }
    }

    // MARK: What the user can do

    func name(_ id: String) -> String { seen[id]?.name ?? rows.first { $0.id == id }?.name ?? "another app" }
    func icon(_ id: String) -> NSImage? { seen[id]?.icon }

    func setVolume(_ id: String, _ value: Double) {
        volumes[id] = value
        store.set(volumes, forKey: "volumes")
        taps[id]?.target = goal(id)
    }

    func move(_ id: String, to index: Int) {
        setOrder(Ranking.moving(id, toVisible: index, visible: rows.map(\.id), order: order))
        rows.sort { (order.firstIndex(of: $0.id) ?? 0) < (order.firstIndex(of: $1.id) ?? 0) }
    }

    func setExcluded(_ id: String, _ value: Bool) {
        if value { excluded.insert(id) } else { excluded.remove(id) }
        store.set(Array(excluded), forKey: "excluded")
        poll()
    }

    private func setOrder(_ next: [String]) {
        order = next
        store.set(next, forKey: "order")
    }

    func status(_ row: Row) -> String {
        if excluded.contains(row.id) { return "Left alone" }
        if failed.contains(row.id) { return "Can’t adjust this app" }
        if !row.playing { return "Quiet" }
        if row.by != nil { return row.speaking ? "Stepped back" : "Quiet" }
        return row.speaking ? "Playing" : "Quiet"
    }

    var headline: String {
        if !started || access == .unknown { return "Waiting for something to play" }
        if !auto { return "Automatic mixing is off" }
        if let row = rows.first(where: { $0.by != nil && $0.speaking }), let by = row.by { return "\(row.name) is stepping back for \(name(by))" }
        if let row = rows.first(where: \.speaking) { return "\(row.name) has the room" }
        return "Nothing is playing"
    }
}
