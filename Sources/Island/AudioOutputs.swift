//
//  AudioOutputs.swift
//  MacShift
//
//  The Mac's audio outputs and the default one, through Core Audio — for
//  the output button in the music island.
//

import AudioToolbox
import CoreAudio
import Foundation

enum AudioOutputs {
    struct Device: Equatable { let id: AudioDeviceID; let name: String }

    static var defaultDevice: AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return id
    }

    static func setDefault(_ id: AudioDeviceID) {
        var id = id
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                   UInt32(MemoryLayout<AudioDeviceID>.size), &id)
    }

    static func all() -> [Device] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            guard hasOutput(id), let name = name(of: id) else { return nil }
            return Device(id: id, name: name)
        }
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func name(of id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name else { return nil }
        return name.takeRetainedValue() as String
    }
}

/// The default output's volume, kept current by Core Audio listeners while
/// the player is open (nothing runs otherwise), for the island's slider.
final class AudioVolume: ObservableObject {
    @Published private(set) var level: Float = 0
    @Published private(set) var deviceName = ""
    /// White fill while the volume is being changed (here or with the keys).
    @Published private(set) var highlighted = false

    private var device = AudioDeviceID(0)
    private var running = false
    private var dragging = false
    private var highlightGeneration = 0
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read(highlight: true) }
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.deviceChanged() }

    private var volumeAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                          mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var defaultAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    func start() {
        guard !running else { return }
        running = true
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, deviceListener)
        attach()
    }

    func stop() {
        guard running else { return }
        running = false
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, deviceListener)
        detach()
    }

    func set(_ value: Float) {
        var v = min(1, max(0, value))
        AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        level = v
        highlight()
    }

    func beginDrag() { dragging = true; highlight() }
    func endDrag() { dragging = false; highlight() }

    private func attach() {
        device = AudioOutputs.defaultDevice
        deviceName = AudioOutputs.all().first { $0.id == device }?.name ?? ""
        AudioObjectAddPropertyListenerBlock(device, &volumeAddress, .main, volumeListener)
        read(highlight: false)
    }

    private func detach() {
        AudioObjectRemovePropertyListenerBlock(device, &volumeAddress, .main, volumeListener)
    }

    private func deviceChanged() {
        guard running else { return }
        detach()
        attach()
    }

    private func read(highlight shouldHighlight: Bool) {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &v) == noErr else { return }
        guard abs(v - level) > 0.001 || !shouldHighlight else { return }
        level = v
        if shouldHighlight { highlight() }
    }

    private func highlight() {
        highlightGeneration += 1
        let generation = highlightGeneration
        if !highlighted { highlighted = true }
        guard !dragging else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.highlightGeneration == generation, !self.dragging else { return }
            self.highlighted = false
        }
    }
}
