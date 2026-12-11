//
//  SystemHUDController.swift
//  Luma
//
//  Volume and brightness keys shown in the notch instead of the system's
//  HUD. A session event tap (Accessibility) listens only to the media-key
//  events (NX_SYSDEFINED); everything else, every other key and every
//  shortcut, never reaches it. A key Luma handles sets the real system
//  value (Core Audio volume and mute; built-in display brightness) and is
//  then taken out of the event stream, so the system's own HUD doesn't
//  appear as well. Whenever Luma can't do the change itself — an output
//  without volume control, no built-in display, the HUD switched off — the
//  key goes through untouched and macOS behaves as always.
//

import AppKit

final class SystemHUDController {
    static let shared = SystemHUDController()

    /// Called on the main thread after a handled key.
    var onVolume: () -> Void = {}
    var onBrightness: () -> Void = {}

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var volumeChangedSinceKeyDown = false

    private let systemDefined = CGEventType(rawValue: 14)!   // NX_SYSDEFINED

    func apply() {
        let s = NotchSettings.shared
        let wanted = (s[.showVolumeHUD] || s[.showBrightnessHUD]) && AXIsProcessTrusted()
        if wanted { start() } else { stop() }
    }

    private func start() {
        guard tap == nil else { return }
        let mask = CGEventMask(1 << systemDefined.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<SystemHUDController>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    private enum Key: Int { case soundUp = 0, soundDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }

    /// Runs on the main run loop (the tap's source is there).
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pass
        }
        guard type == systemDefined, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return pass }
        let data = ns.data1
        guard let key = Key(rawValue: (data & 0xFFFF0000) >> 16) else { return pass }
        let down = ((data & 0xFF00) >> 8) == 0xA
        let flags = ns.modifierFlags
        let fine = flags.contains(.option) && flags.contains(.shift)
        // ⌥ alone opens the Sound / Displays settings in macOS: leave it.
        if flags.contains(.option) && !flags.contains(.shift) { return pass }
        let settings = NotchSettings.shared

        switch key {
        case .soundUp, .soundDown, .mute:
            guard settings[.showVolumeHUD], SystemAudio.shared.canSetVolume else { return pass }
            if down {
                if key == .mute {
                    SystemAudio.shared.toggleMute()
                } else {
                    SystemAudio.shared.step(up: key == .soundUp, fine: fine)
                }
                volumeChangedSinceKeyDown = true
                onVolume()
            } else if volumeChangedSinceKeyDown, key != .mute {
                volumeChangedSinceKeyDown = false
                SoundManager.play(.volume)   // macOS plays its click on release
            }
            return nil
        case .brightnessUp, .brightnessDown:
            guard settings[.showBrightnessHUD], DisplayBrightness.isAvailable else { return pass }
            if down {
                guard BrightnessLevel.shared.step(up: key == .brightnessUp, fine: fine) else { return pass }
                onBrightness()
            }
            return nil
        }
    }
}
