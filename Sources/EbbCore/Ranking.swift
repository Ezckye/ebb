// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

/// Where an app lands in the ranking the first time it is heard.
/// After that only the user moves it.
public enum Ranking {
    public static let calls: Set<String> = [
        "us.zoom.xos", "com.microsoft.teams2", "com.apple.FaceTime", "com.hnc.Discord",
    ]
    public static let music: Set<String> = ["com.apple.Music", "com.spotify.client"]

    /// Calls start at the top and music players at the bottom, so that a new
    /// user's music never quiets a message chime unless they ask for that.
    public static func adding(_ id: String, to order: [String]) -> [String] {
        guard !order.contains(id) else { return order }
        var next = order
        if calls.contains(id) {
            next.insert(id, at: next.firstIndex { !calls.contains($0) } ?? next.count)
        } else if music.contains(id) {
            next.append(id)
        } else {
            // Above the run of music players at the end, wherever the user keeps others.
            var index = next.count
            while index > 0, music.contains(next[index - 1]) { index -= 1 }
            next.insert(id, at: index)
        }
        return next
    }

    /// Moves an app within the apps on screen and keeps hidden apps in their places.
    public static func moving(_ id: String, toVisible target: Int, visible: [String], order: [String]) -> [String] {
        var shown = visible.filter { $0 != id }
        shown.insert(id, at: min(max(target, 0), shown.count))
        let slots = Set(visible)
        var queue = shown.makeIterator()
        return order.map { slots.contains($0) ? queue.next() ?? $0 : $0 }
    }
}
