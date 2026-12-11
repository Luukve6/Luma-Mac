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

/// The default output's volume and mute: read and set through Core Audio,
/// kept current by listeners while something shows it (the player's volume
/// row, the volume HUD); nothing runs otherwise.
final class SystemAudio: ObservableObject {
    static let shared = SystemAudio()

    @Published private(set) var level: Float = 0
    @Published private(set) var muted = false
    @Published private(set) var deviceName = ""
    /// White fill while the volume is being changed (here or with the keys).
    @Published private(set) var highlighted = false

    private var device = AudioDeviceID(0)
    private var users = 0
    private var dragging = false
    private var highlightGeneration = 0
    private lazy var volumeListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.read(highlight: true) }
    private lazy var deviceListener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.deviceChanged() }

    private var volumeAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                          mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var muteAddress = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute,
                                                        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    private var defaultAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    /// Listeners on while at least one user shows the volume.
    func start() {
        users += 1
        guard users == 1 else { return }
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, deviceListener)
        attach()
    }

    func stop() {
        guard users > 0 else { return }
        users -= 1
        guard users == 0 else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultAddress, .main, deviceListener)
        detach()
    }

    /// Whether the current output's volume can be set (HDMI and some USB
    /// outputs can't; the system then keeps its own behaviour).
    var canSetVolume: Bool {
        let id = AudioOutputs.defaultDevice
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(id, &volumeAddress, &settable) == noErr && settable.boolValue
    }

    func set(_ value: Float) {
        if users == 0 { device = AudioOutputs.defaultDevice }
        var v = min(1, max(0, value))
        AudioObjectSetPropertyData(device, &volumeAddress, 0, nil, UInt32(MemoryLayout<Float32>.size), &v)
        level = v
        if v > 0, muted { setMuted(false) }
        highlight()
    }

    /// One key press: a sixteenth, or a quarter of that with ⌥⇧ (as macOS).
    func step(up: Bool, fine: Bool) {
        refreshNow()
        let unit: Float = fine ? 1 / 64 : 1 / 16
        let target = ((level / unit).rounded() + (up ? 1 : -1)) * unit
        if up, muted { setMuted(false) }
        set(target)
    }

    func setMuted(_ value: Bool) {
        if users == 0 { device = AudioOutputs.defaultDevice }
        var m: UInt32 = value ? 1 : 0
        AudioObjectSetPropertyData(device, &muteAddress, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
        muted = value
        highlight()
    }

    func toggleMute() { refreshNow(); setMuted(!muted) }

    /// Reads the current output's state without listeners.
    func refreshNow() {
        if users == 0 { device = AudioOutputs.defaultDevice }
        read(highlight: false)
    }

    func beginDrag() { dragging = true; highlight() }
    func endDrag() { dragging = false; highlight() }

    private func attach() {
        device = AudioOutputs.defaultDevice
        deviceName = AudioOutputs.all().first { $0.id == device }?.name ?? ""
        AudioObjectAddPropertyListenerBlock(device, &volumeAddress, .main, volumeListener)
        AudioObjectAddPropertyListenerBlock(device, &muteAddress, .main, volumeListener)
        read(highlight: false)
    }

    private func detach() {
        AudioObjectRemovePropertyListenerBlock(device, &volumeAddress, .main, volumeListener)
        AudioObjectRemovePropertyListenerBlock(device, &muteAddress, .main, volumeListener)
    }

    private func deviceChanged() {
        guard users > 0 else { return }
        detach()
        attach()
    }

    private func read(highlight shouldHighlight: Bool) {
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        let gotVolume = AudioObjectGetPropertyData(device, &volumeAddress, 0, nil, &size, &v) == noErr
        var m: UInt32 = 0
        var msize = UInt32(MemoryLayout<UInt32>.size)
        let gotMute = AudioObjectGetPropertyData(device, &muteAddress, 0, nil, &msize, &m) == noErr
        let changed = (gotVolume && abs(v - level) > 0.001) || (gotMute && (m != 0) != muted)
        if gotVolume { level = v }
        if gotMute { muted = m != 0 }
        if shouldHighlight, changed { highlight() }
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
