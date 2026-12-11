//
//  SystemServices.swift
//  Luma
//
//  Small system watchers for the notch, all event-driven:
//  - LockScreenManager: the real lock state of this user session.
//  - BrightnessLevel: the built-in display's brightness (via the compat module).
//  - ChargingMonitor: power adapter plugged in (IOKit power sources).
//  - SoundManager: short system sounds as feedback.
//  - MenuBarSpace: room the menu bar leaves beside the notch.
//

import AppKit
import IOKit.ps

// MARK: - Lock state

final class LockScreenManager {
    static let shared = LockScreenManager()

    private(set) var isLocked = false
    var onChange: (_ locked: Bool) -> Void = { _ in }
    private var observers: [NSObjectProtocol] = []

    /// The window server's own flag for this session.
    static var sessionIsLocked: Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (info["CGSSessionScreenIsLocked"] as? Bool) == true
    }

    func start() {
        guard observers.isEmpty else { return }
        isLocked = Self.sessionIsLocked
        let dnc = DistributedNotificationCenter.default()
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.update(true)
        })
        observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            // Trust the window server, not the notification alone.
            self?.update(Self.sessionIsLocked)
        })
        let ws = NSWorkspace.shared.notificationCenter
        // Fast user switching: another user's session is in front.
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update(true)
        })
        observers.append(ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.update(Self.sessionIsLocked)
        })
        // Wake and display wake: re-read the real state.
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.update(Self.sessionIsLocked)
            })
        }
    }

    private func update(_ locked: Bool) {
        Log.core.debug("lock state: \(locked ? "locked" : "unlocked", privacy: .public) (was \(self.isLocked ? "locked" : "unlocked", privacy: .public))")
        guard locked != isLocked else { return }
        isLocked = locked
        onChange(locked)
    }
}

// MARK: - Brightness

final class BrightnessLevel: ObservableObject {
    static let shared = BrightnessLevel()
    @Published private(set) var level: Float = 0

    var isAvailable: Bool { DisplayBrightness.isAvailable }

    /// A sixteenth per key press, a quarter of that with ⌥⇧ (as macOS).
    func step(up: Bool, fine: Bool) -> Bool {
        guard let current = DisplayBrightness.get() else { return false }
        let unit: Float = fine ? 1 / 64 : 1 / 16
        let target = min(1, max(0, ((current / unit).rounded() + (up ? 1 : -1)) * unit))
        guard DisplayBrightness.set(target) else { return false }
        level = target
        return true
    }

    func refresh() { if let v = DisplayBrightness.get() { level = v } }
}

// MARK: - Charging

final class ChargingMonitor {
    /// Power connected, Low Power Mode switched on, or the battery reaching
    /// 20 % / 10 % on battery power (as the iPhone warns).
    var onNotice: (_ notice: BatteryNotice, _ level: Int) -> Void = { _, _ in }
    private var source: CFRunLoopSource?
    private var powerObserver: NSObjectProtocol?
    private var wasPluggedIn = false
    private var lastLevel = 100
    private var wasLowPower = false

    static var lowPowerMode: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }

    func start() {
        guard source == nil, Self.hasBattery else { return }
        let s = Self.state()
        wasPluggedIn = s.plugged
        lastLevel = s.level
        wasLowPower = Self.lowPowerMode
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<ChargingMonitor>.fromOpaque(context).takeUnretainedValue().changed()
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        powerObserver = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            self?.lowPowerChanged()
        }
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        if let powerObserver { NotificationCenter.default.removeObserver(powerObserver) }
        powerObserver = nil
    }

    private func changed() {
        let s = Self.state()
        if s.plugged, !wasPluggedIn {
            onNotice(.charging(lowPower: Self.lowPowerMode), s.level)
        } else if !s.plugged, let threshold = [20, 10].first(where: { s.level <= $0 && lastLevel > $0 }) {
            _ = threshold
            onNotice(.lowBattery, s.level)
        }
        wasPluggedIn = s.plugged
        lastLevel = s.level
    }

    private func lowPowerChanged() {
        let on = Self.lowPowerMode
        defer { wasLowPower = on }
        guard on, !wasLowPower else { return }
        onNotice(.lowPower, Self.state().level)
    }

    static var hasBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return false }
        return !list.isEmpty
    }

    static func state() -> (plugged: Bool, level: Int) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any] else { return (false, 0) }
        let plugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
        let maximum = max(1, desc[kIOPSMaxCapacityKey] as? Int ?? 100)
        return (plugged, current * 100 / maximum)
    }
}

// MARK: - Sounds

/// Short feedback sounds, played from macOS's own sound files where they
/// exist (nothing is copied into Luma) with system sounds as fallback.
enum SoundManager {
    enum Effect {
        case lock, unlock, photo, volume

        var paths: [String] {
            switch self {
            case .lock: ["/System/Library/Frameworks/SecurityInterface.framework/Versions/A/Resources/lockClosing.aif"]
            case .unlock: ["/System/Library/Frameworks/SecurityInterface.framework/Versions/A/Resources/lockOpening.aif"]
            case .photo: ["/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/Shutter.aif"]
            case .volume: ["/System/Library/LoginPlugins/BezelServices.loginPlugin/Contents/Resources/volume.aiff"]
            }
        }
        var fallback: String { self == .volume ? "Pop" : "Tink" }
        var toggle: NotchSettings.Toggle {
            switch self {
            case .lock: .soundLock
            case .unlock: .soundUnlock
            case .photo: .soundPhoto
            case .volume: .soundVolumeFeedback
            }
        }
    }

    private static var cache: [String: NSSound] = [:]

    static func play(_ effect: Effect) {
        let settings = NotchSettings.shared
        guard settings[.sounds], settings[effect.toggle] else { return }
        // Volume feedback follows the system setting "Play feedback when
        // volume is changed", so there is never a sound the user turned off.
        if effect == .volume,
           let feedback = CFPreferencesCopyAppValue("com.apple.sound.beep.feedback" as CFString, kCFPreferencesAnyApplication) as? Int,
           feedback == 0 { return }
        let path = effect.paths.first { FileManager.default.fileExists(atPath: $0) }
        let key = path ?? effect.fallback
        let sound = cache[key] ?? (path.flatMap { NSSound(contentsOfFile: $0, byReference: true) } ?? NSSound(named: effect.fallback))
        guard let sound else { return }
        cache[key] = sound
        sound.volume = Float(settings[.soundVolume])
        sound.stop()
        sound.play()
    }
}

