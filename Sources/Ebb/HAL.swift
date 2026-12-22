// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import CoreAudio
import Foundation

struct AudioError: Error, CustomStringConvertible {
    let step: String
    let status: OSStatus
    var description: String { "\(step) failed (\(status))" }
}

func check(_ status: OSStatus, _ step: String) throws {
    if status != noErr { throw AudioError(step: step, status: status) }
}

/// Small wrappers over Core Audio's property calls.
extension AudioObjectID {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static let none = AudioObjectID(kAudioObjectUnknown)

    private func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// `T` must be a plain C value.
    func value<T>(_ selector: AudioObjectPropertySelector, _ initial: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
        var where_ = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        var result = initial
        let status = withUnsafeMutablePointer(to: &result) { AudioObjectGetPropertyData(self, &where_, 0, nil, &size, $0) }
        return status == noErr ? result : nil
    }

    /// `T` must be a plain C value. Returns whether macOS accepted it.
    @discardableResult
    func set<T>(_ selector: AudioObjectPropertySelector, _ value: T, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var where_ = address(selector, scope)
        return withUnsafePointer(to: value) { AudioObjectSetPropertyData(self, &where_, 0, nil, UInt32(MemoryLayout<T>.size), $0) } == noErr
    }

    func canSet(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> Bool {
        var where_ = address(selector, scope)
        var answer = DarwinBoolean(false)
        return AudioObjectHasProperty(self, &where_) && AudioObjectIsPropertySettable(self, &where_, &answer) == noErr && answer.boolValue
    }

    func ids(_ selector: AudioObjectPropertySelector) -> [AudioObjectID] {
        var where_ = address(selector, kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(self, &where_, 0, nil, &size) == noErr, size > 0 else { return [] }
        var result = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        let status = result.withUnsafeMutableBufferPointer { AudioObjectGetPropertyData(self, &where_, 0, nil, &size, $0.baseAddress!) }
        guard status == noErr else { return [] }
        return Array(result.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    func string(_ selector: AudioObjectPropertySelector) -> String? {
        let found: Unmanaged<CFString>?? = value(selector, Unmanaged<CFString>?.none)
        guard let reference = found ?? nil else { return nil }
        return reference.takeRetainedValue() as String
    }

    func flag(_ selector: AudioObjectPropertySelector) -> Bool { (value(selector, UInt32(0)) ?? 0) != 0 }

    static var defaultOutput: AudioObjectID? {
        let id = AudioObjectID.system.value(kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID.none)
        return id == AudioObjectID.none ? nil : id
    }
}

/// Calls back on the main queue when a property changes, until released.
final class AudioListener {
    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let block: AudioObjectPropertyListenerBlock

    init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ change: @escaping @MainActor () -> Void) {
        self.object = object
        address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        block = { _, _ in MainActor.assumeIsolated { change() } }
        AudioObjectAddPropertyListenerBlock(object, &address, DispatchQueue.main, block)
    }

    deinit { AudioObjectRemovePropertyListenerBlock(object, &address, DispatchQueue.main, block) }
}
