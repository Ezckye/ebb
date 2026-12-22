// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import EbbCore
import Foundation

/// Takes over one app's sound: a process tap reads it, a private aggregate device
/// carries it to the current output, and the callback applies a gain on the way.
///
/// If Ebb quits or crashes, macOS destroys the tap and the app plays normally again.
final class AppTap {
    enum Mode {
        /// Only measures. The app keeps playing by itself; used to learn whether access was allowed.
        case listen
        /// Replaces the app's own output with the adjusted sound.
        case control
    }

    /// Shared with the audio thread. Every field is an aligned 32-bit value.
    private struct Shared {
        var target: Float
        var gain: Float
        var down: Float = 0.001
        var up: Float = 0.001
        var peak: Float = 0
        var beats: UInt32 = 0
    }

    let objects: [AudioObjectID]
    let mode: Mode
    private let shared: UnsafeMutablePointer<Shared>
    private var tap = AudioObjectID.none
    private var aggregate = AudioObjectID.none
    private var proc: AudioDeviceIOProcID?

    var target: Float {
        get { shared.pointee.target }
        set { shared.pointee.target = newValue }
    }
    var gain: Float { shared.pointee.gain }
    var beats: UInt32 { shared.pointee.beats }

    /// The loudest sample since the last call, before any gain.
    func takePeak() -> Float {
        let peak = shared.pointee.peak
        shared.pointee.peak = 0
        return peak
    }

    init(objects: [AudioObjectID], mode: Mode, startingAt gain: Float, target: Float) {
        self.objects = objects
        self.mode = mode
        shared = .allocate(capacity: 1)
        shared.initialize(to: Shared(target: target, gain: gain))
    }

    deinit {
        stop()
        shared.deallocate()
    }

    func start(outputUID: String) throws {
        do { try build(outputUID) } catch {
            stop()
            throw error
        }
    }

    private func build(_ outputUID: String) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: objects)
        description.uuid = UUID()
        description.name = "Ebb"
        description.isPrivate = true
        description.muteBehavior = mode == .control ? .mutedWhenTapped : .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tap), "Create tap")

        let settings: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ebb",
            kAudioAggregateDeviceUIDKey: Outputs.ownPrefix + UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapUIDKey: description.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(settings as CFDictionary, &aggregate), "Create device")

        guard let format = aggregate.value(kAudioDevicePropertyStreamFormat, AudioStreamBasicDescription(), scope: kAudioDevicePropertyScopeOutput),
              format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              format.mBitsPerChannel == 32, format.mSampleRate > 0
        else { throw AudioError(step: "Read format", status: kAudioDeviceUnsupportedFormatError) }
        shared.pointee.down = Render.step(seconds: 0.10, rate: format.mSampleRate)
        shared.pointee.up = Render.step(seconds: 0.40, rate: format.mSampleRate)

        let block = Self.callback(shared, silent: mode == .listen)
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil, block), "Create callback")
        try check(AudioDeviceStart(aggregate, proc), "Start device")
    }

    /// Runs on the audio thread. It captures only the shared pointer, which outlives it:
    /// `stop` destroys the callback before `deinit` frees the memory.
    private static func callback(_ shared: UnsafeMutablePointer<Shared>, silent: Bool) -> AudioDeviceIOBlock {
        { _, input, _, output, _ in
            let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let sinks = UnsafeMutableAudioBufferListPointer(output)
            shared.pointee.beats &+= 1
            for sink in sinks { if let data = sink.mData { memset(data, 0, Int(sink.mDataByteSize)) } }

            // The tap's stream follows the output device's own inputs. Taking the last one
            // matters on a headset or interface, where the first stream is its microphone.
            guard let source = sources.last, let data = source.mData, source.mNumberChannels > 0 else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            let count = Int(source.mDataByteSize) / MemoryLayout<Float>.size
            shared.pointee.peak = max(shared.pointee.peak, Render.peak(samples, count: count))
            if silent { return }

            let inChannels = Int(source.mNumberChannels)
            let total = sinks.reduce(0) { $0 + Int($1.mNumberChannels) }
            let from = shared.pointee.gain, to = shared.pointee.target
            let step = to < from ? shared.pointee.down : shared.pointee.up
            var offset = 0, reached = from
            for sink in sinks {
                let outChannels = Int(sink.mNumberChannels)
                guard outChannels > 0, let out = sink.mData else { continue }
                let frames = min(count / inChannels, Int(sink.mDataByteSize) / MemoryLayout<Float>.size / outChannels)
                reached = Render.mix(input: samples, inChannels: inChannels, output: out.assumingMemoryBound(to: Float.self),
                                     outChannels: outChannels, offset: offset, total: total, frames: frames, from: from, to: to, step: step)
                offset += outChannels
            }
            shared.pointee.gain = reached
        }
    }

    /// Order matters to Core Audio: device, callback, aggregate, tap.
    func stop() {
        if aggregate != AudioObjectID.none {
            if let proc {
                AudioDeviceStop(aggregate, proc)
                AudioDeviceDestroyIOProcID(aggregate, proc)
            }
            AudioHardwareDestroyAggregateDevice(aggregate)
        }
        if tap != AudioObjectID.none { AudioHardwareDestroyProcessTap(tap) }
        proc = nil
        aggregate = .none
        tap = .none
    }
}
