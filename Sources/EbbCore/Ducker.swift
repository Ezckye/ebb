// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

/// Decides which apps step back, from what each app is playing and the user's ranking.
/// The ranking is the only rule: any app that is speaking quiets every app below it.
public struct Ducker: Sendable {
    public struct Settings: Equatable, Sendable {
        /// Level an app drops to while it steps back, 0...1.
        public var quiet: Float
        /// Silence needed before the apps below return, in seconds.
        public var hold: Double
        /// Sounds shorter than this never quiet anything, in seconds.
        public var minimum: Double
        public init(quiet: Float = 0.2, hold: Double = 1.5, minimum: Double = 0.4) {
            self.quiet = quiet
            self.hold = hold
            self.minimum = minimum
        }
    }

    private struct Voice: Sendable {
        var start: Double
        var last: Double
        var counts: Bool
    }

    /// Peaks below this (about -50 dB) are treated as silence.
    public static let floor: Float = 0.003
    /// Gaps shorter than this do not end a sound that has yet to count.
    static let gap = 0.35

    private var voices: [String: Voice] = [:]
    public init() {}

    /// Reports the peak an app produced since the last call, before any gain.
    public mutating func hear(_ id: String, peak: Float, at now: Double, _ settings: Settings) {
        let known = voices[id]
        let patience = known?.counts == true ? settings.hold : Self.gap
        let expired = known.map { now - $0.last > patience } ?? true
        if peak > Self.floor {
            var voice = expired ? Voice(start: now, last: now, counts: false) : known!
            voice.last = now
            if now - voice.start >= settings.minimum { voice.counts = true }
            voices[id] = voice
        } else if expired {
            voices[id] = nil
        }
    }

    public mutating func forget(_ id: String) { voices[id] = nil }

    public func isSpeaking(_ id: String) -> Bool { voices[id]?.counts ?? false }

    /// For each app that must step back, the highest ranked app it steps back for.
    public func steppingBack(order: [String]) -> [String: String] {
        var result: [String: String] = [:]
        var top: String?
        for id in order {
            if let top { result[id] = top } else if isSpeaking(id) { top = id }
        }
        return result
    }
}
