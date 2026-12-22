// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import AudioToolbox
import CoreAudio
import Observation

/// The Mac's sound outputs: which there are, which is in use, and how loud it is.
/// Stays in step with the volume keys, Control Center and System Settings.
@MainActor @Observable
final class Outputs {
    struct Device: Identifiable, Equatable {
        let id: AudioObjectID
        let name: String
        let symbol: String
    }

    /// Marks the private devices Ebb makes for its taps, so that they are never offered.
    nonisolated static let ownPrefix = "app.ebb.tap."

    private(set) var devices: [Device] = []
    private(set) var current: Device?
    /// Nil when the device has no volume macOS can set, such as many HDMI displays.
    private(set) var volume: Double?
    private(set) var muted = false
    private(set) var canMute = false

    @ObservationIgnored private var system: [AudioListener] = []
    @ObservationIgnored private var device: [AudioListener] = []
    @ObservationIgnored private var attached = AudioObjectID.none
    private static let scope = AudioObjectPropertyScope(kAudioDevicePropertyScopeOutput)
    private static let volumeKey = AudioObjectPropertySelector(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)

    func start() {
        guard system.isEmpty else { return }
        system = [
            AudioListener(.system, kAudioHardwarePropertyDevices) { [weak self] in self?.refresh() },
            AudioListener(.system, kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in self?.refresh() },
        ]
        refresh()
    }

    /// Makes a device the Mac's output. The mixer hears about it from macOS and moves its apps over.
    func select(_ target: Device) {
        guard target.id != current?.id else { return }
        let done = AudioObjectID.system.set(kAudioHardwarePropertyDefaultOutputDevice, target.id)
        Log.note("switch output to \(target.name): \(done ? "done" : "refused")")
        refresh()
    }

    func setVolume(_ value: Double) {
        guard attached != AudioObjectID.none, volume != nil else { return }
        if muted, value > 0 { setMuted(false) }
        if attached.set(Self.volumeKey, Float32(min(max(value, 0), 1)), scope: Self.scope) { volume = value } else { readVolume() }
    }

    func setMuted(_ value: Bool) {
        guard canMute else { return }
        if attached.set(kAudioDevicePropertyMute, UInt32(value ? 1 : 0), scope: Self.scope) { muted = value } else { readVolume() }
    }

    private func refresh() {
        let found = AudioObjectID.system.ids(kAudioHardwarePropertyDevices).compactMap(Self.describe)
        if found != devices { devices = found }
        let id = AudioObjectID.defaultOutput ?? AudioObjectID.none
        let next = found.first { $0.id == id }
        if next != current { current = next }
        guard id != attached else { return }
        attached = id
        device = []
        volume = nil
        muted = false
        canMute = false
        guard id != AudioObjectID.none else { return }
        canMute = id.canSet(kAudioDevicePropertyMute, scope: Self.scope)
        device = [Self.volumeKey, AudioObjectPropertySelector(kAudioDevicePropertyMute)].map { key in
            AudioListener(id, key, scope: Self.scope) { [weak self] in self?.readVolume() }
        }
        readVolume()
    }

    private func readVolume() {
        let level = attached.canSet(Self.volumeKey, scope: Self.scope) ? attached.value(Self.volumeKey, Float32(0), scope: Self.scope) : nil
        let next = level.map { Double($0) }
        if next != volume { volume = next }
        let silent = canMute && (attached.value(kAudioDevicePropertyMute, UInt32(0), scope: Self.scope) ?? 0) != 0
        if silent != muted { muted = silent }
    }

    private static func describe(_ id: AudioObjectID) -> Device? {
        guard (id.value(kAudioDevicePropertyDeviceCanBeDefaultDevice, UInt32(0), scope: scope) ?? 0) != 0,
              let uid = id.string(kAudioDevicePropertyDeviceUID), !uid.hasPrefix(ownPrefix),
              let name = id.string(kAudioObjectPropertyName) else { return nil }
        return Device(id: id, name: name, symbol: symbol(id, name.lowercased()))
    }

    private static func symbol(_ id: AudioObjectID, _ name: String) -> String {
        switch id.value(kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 {
        case kAudioDeviceTransportTypeBuiltIn: name.contains("headphone") ? "headphones" : "speaker.wave.2"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if name.contains("airpods max") { "airpodsmax" } else if name.contains("airpods pro") { "airpodspro" } else if name.contains("airpods") { "airpods.gen3" } else { "headphones" }
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: "display"
        case kAudioDeviceTransportTypeAirPlay: "airplay.audio"
        default: "hifispeaker"
        }
    }
}
