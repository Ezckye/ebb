// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import XCTest
@testable import EbbCore

final class DuckerTests: XCTestCase {
    let order = ["call", "video", "music"]
    /// Plays scripted sounds at 20 Hz and returns who steps back at the end.
    func run(_ sounds: [String: [ClosedRange<Double>]], until end: Double, order: [String]? = nil) -> [String: String] {
        var ducker = Ducker()
        let settings = Ducker.Settings()
        for i in 0...Int((end * 20).rounded()) {
            let t = Double(i) / 20
            for id in self.order {
                let on = sounds[id]?.contains { $0.contains(t) } ?? false
                ducker.hear(id, peak: on ? 0.5 : 0, at: t, settings)
            }
        }
        return ducker.steppingBack(order: order ?? self.order)
    }

    func testVideoQuietsMusicOnlyAfterMinimum() {
        XCTAssertEqual(run(["video": [1...9]], until: 1.2), [:])
        XCTAssertEqual(run(["video": [1...9]], until: 1.6), ["music": "video"])
    }
    func testPingIsIgnored() {
        XCTAssertEqual(run(["video": [1...1.2]], until: 1.7), [:])
        XCTAssertEqual(run(["video": [1...1.2, 3...3.2, 5...5.2]], until: 5.6), [:])
    }
    func testPauseDoesNotEndSpeech() {
        XCTAssertEqual(run(["video": [1...4, 5...8]], until: 4.9), ["music": "video"])
    }
    func testMusicReturnsAfterHold() {
        XCTAssertEqual(run(["video": [1...4]], until: 5.4), ["music": "video"])
        XCTAssertEqual(run(["video": [1...4]], until: 5.7), [:])
    }
    func testHighestSpeakerWinsAndSilentAppsAreCoveredToo() {
        XCTAssertEqual(run(["call": [0...9], "video": [0...9]], until: 3), ["video": "call", "music": "call"])
    }
    func testRankingIsTheOnlyRule() {
        XCTAssertEqual(run(["music": [0...9], "call": [0...9]], until: 3, order: ["music", "call", "video"]),
                       ["call": "music", "video": "music"])
    }
}

final class RankingTests: XCTestCase {
    func testFirstPlaces() {
        var o: [String] = []
        for id in ["com.spotify.client", "browser", "us.zoom.xos", "chat", "com.apple.Music"] { o = Ranking.adding(id, to: o) }
        XCTAssertEqual(o, ["us.zoom.xos", "browser", "chat", "com.spotify.client", "com.apple.Music"])
        XCTAssertEqual(Ranking.adding("chat", to: o), o)
    }
    func testNewAppRespectsMusicTheUserMovedUp() {
        XCTAssertEqual(Ranking.adding("new", to: ["com.apple.Music", "browser"]), ["com.apple.Music", "browser", "new"])
    }
    func testMoveKeepsHiddenAppsInPlace() {
        XCTAssertEqual(Ranking.moving("c", toVisible: 0, visible: ["a", "c"], order: ["a", "hidden", "c", "z"]), ["c", "hidden", "a", "z"])
        XCTAssertEqual(Ranking.moving("a", toVisible: 9, visible: ["a", "c"], order: ["a", "hidden", "c"]), ["c", "hidden", "a"])
    }
}

final class RenderTests: XCTestCase {
    func mix(_ input: [Float], _ ic: Int, out oc: Int, offset: Int = 0, total: Int, from: Float = 1, to: Float = 1, step: Float = 1) -> ([Float], Float) {
        let frames = input.count / ic
        var out = [Float](repeating: 9, count: frames * oc)
        let g = input.withUnsafeBufferPointer { i in out.withUnsafeMutableBufferPointer { o in
            Render.mix(input: i.baseAddress!, inChannels: ic, output: o.baseAddress!, outChannels: oc, offset: offset, total: total, frames: frames, from: from, to: to, step: step) } }
        return (out, g)
    }
    func testLayouts() {
        XCTAssertEqual(mix([1, 2, 3, 4], 2, out: 2, total: 2).0, [1, 2, 3, 4])
        XCTAssertEqual(mix([1, 3], 2, out: 1, total: 1).0, [2])
        XCTAssertEqual(mix([1, 2], 2, out: 4, total: 4).0, [1, 2, 0, 0])
        XCTAssertEqual(mix([1, 2], 2, out: 1, offset: 1, total: 2).0, [2])
        XCTAssertEqual(mix([5], 1, out: 2, total: 2).0, [5, 5])
    }
    func testRampReachesTargetWithoutJumps() {
        let (out, g) = mix([Float](repeating: 1, count: 48000), 1, out: 1, total: 1, from: 1, to: 0.2, step: Render.step(seconds: 0.07, rate: 48000))
        XCTAssertEqual(g, 0.2, accuracy: 1e-4)
        XCTAssertLessThan(zip(out, out.dropFirst()).map { abs($0 - $1) }.max()!, 0.0005)
        XCTAssertEqual(out[Int(0.3 * 48000)], 0.2, accuracy: 0.02)
    }
}
