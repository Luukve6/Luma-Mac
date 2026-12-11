//
//  SelfieController.swift
//  Luma
//
//  Selfie: a camera mirror that grows out of the notch, opened from its own
//  menu bar icon (or a shortcut). It is one of the notch's activities, so
//  it morphs straight from and to whatever the notch shows. The camera runs
//  only while the selfie is open (started off the main thread, so the
//  animation never waits for it) and stops completely on close or lock.
//  Without a usable camera nothing opens; a short notch message says why.
//

import AppKit
import AVFoundation
import Combine
import SwiftUI

final class SelfieController: NSObject {
    static let shared = SelfieController()

    private let settings = SettingsStore.shared
    private var camera: CameraMirror { NotchStateManager.shared.camera }
    private var cameraWatch: AnyObject?
    private var statusItem: NSStatusItem?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.toggle() }
    private var registeredHotKey: (Int, Int)?

    private(set) var isOpen = false
    private var keyTap: CFMachPort?
    private var keyTapSource: CFRunLoopSource?
    private var stopGeneration = 0

    // MARK: Settings

    func apply() {
        if settings.notchMirrorEnabled && settings.notchMirrorShowIcon {
            installStatusItem()
        } else {
            removeStatusItem()
        }
        let wanted = settings.notchMirrorEnabled && settings.notchMirrorHotKeyCode >= 0
            ? (settings.notchMirrorHotKeyCode, settings.notchMirrorHotKeyModifiers) : nil
        if wanted?.0 != registeredHotKey?.0 || wanted?.1 != registeredHotKey?.1 {
            hotKey.unregister()
            registeredHotKey = nil
            if let (code, mods) = wanted,
               hotKey.register(keyCode: code, modifiers: NSEvent.ModifierFlags(rawValue: UInt(mods))) {
                registeredHotKey = (code, mods)
            }
        }
        if !settings.notchMirrorEnabled { close(animated: false) }
    }

    /// Temporarily releases the shortcut (while recording a new one).
    func suspendHotKey() { hotKey.unregister(); registeredHotKey = nil }

    // MARK: Menu bar icon

    private func installStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(statusClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Selfie"
        }
        statusItem = item
        refreshIcon()
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private func refreshIcon() {
        let image = NSImage(systemSymbolName: isOpen ? "camera.fill" : "camera", accessibilityDescription: "Selfie")
        image?.isTemplate = true
        statusItem?.button?.image = image
    }

    @objc private func statusClicked() { toggle() }

    // MARK: Open / close

    func toggle() {
        isOpen ? close(animated: true, reason: "toggle") : open()
    }

    /// Whether the pointer is on the camera icon. Menu bar items may be
    /// drawn by another process, so a press on the icon can arrive as a
    /// click outside Luma. Such a press is left to the icon's own action
    /// (toggle), which follows on mouse-up.
    private var pointerOnIcon: Bool {
        guard let frame = statusItem?.button?.window?.frame else { return false }
        return frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    private let manager = NotchStateManager.shared

    func open() {
        guard settings.notchMirrorEnabled, !isOpen, !LockScreenManager.shared.isLocked else { return }
        // Checked every time: external webcams come and go.
        guard CameraMirror.preferredDevice() != nil else {
            manager.showToast(NotchToast(symbol: "camera.slash", text: "No camera available"))
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            manager.showToast(NotchToast(symbol: "video.slash", text: "Camera access denied"))
            return
        default: break
        }
        isOpen = true
        refreshIcon()
        stopGeneration += 1
        camera.stop()    // a session from a close still fading out
        camera.start()
        watchCamera()
        manager.setSelfie(true)
        installMonitors()
    }

    /// Camera failures after opening close the selfie with a message.
    private func watchCamera() {
        cameraWatch = camera.$state.dropFirst().sink { [weak self] state in
            guard let self, self.isOpen else { return }
            switch state {
            case .denied:
                self.close(animated: true, reason: "denied")
                self.manager.showToast(NotchToast(symbol: "video.slash", text: "Camera access denied"))
            case .unavailable:
                self.close(animated: true, reason: "unavailable")
                self.manager.showToast(NotchToast(symbol: "camera.slash", text: "Camera unavailable"))
            default: break
            }
        } as AnyObject
    }

    func close(animated: Bool, reason: String = "") {
        guard isOpen else { return }
        Log.core.debug("selfie close: \(reason, privacy: .public)")
        isOpen = false
        refreshIcon()
        removeMonitors()
        cameraWatch = nil
        manager.setSelfie(false)
        // The camera stops once the image has faded out (no black frame
        // while it is still visible) — at once when not animated.
        stopGeneration += 1
        let generation = stopGeneration
        guard animated else { camera.stop(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.isOpen, self.stopGeneration == generation else { return }
            self.camera.stop()
        }
    }

    // MARK: Closing triggers (installed only while open)

    private func installMonitors() {
        removeMonitors()
        // A click in any other app, or Escape anywhere, closes the mirror.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            guard let self, !self.pointerOnIcon else { return }
            self.close(animated: true, reason: "global click")
        }) { monitors.append(m) }
        // Esc closes, Space takes a photo. A key tap (Accessibility) takes
        // only these two keys, without modifiers, away from the front app
        // while the selfie is open; every other key passes untouched.
        if !installKeyTap(), let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53 { self?.close(animated: true, reason: "global esc") }
        }) { monitors.append(m) }
        // Clicks in Luma's own windows (Settings) close it too — except on
        // the notch itself and on the menu bar icon, which toggles.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self else { return event }
            if event.window !== self.manager.panelWindow && event.window !== self.statusItem?.button?.window {
                self.close(animated: true, reason: "local click")
            }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, self.isOpen else { return event }
            let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
            if event.keyCode == 53 && plain { self.close(animated: true, reason: "esc"); return nil }
            if event.keyCode == 49 && plain && !event.isARepeat { self.takePhoto(); return nil }
            return event
        }) { monitors.append(m) }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.close(animated: false, reason: "screen change")
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.close(animated: false)
        })
    }

    /// Session key tap for Esc and Space, installed only while open.
    private func installKeyTap() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let me = Unmanaged<SelfieController>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = me.keyTap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let mods = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl])
            guard mods.isEmpty, code == 53 || code == 49 else { return Unmanaged.passUnretained(event) }
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            DispatchQueue.main.async {
                guard me.isOpen else { return }
                if code == 53 { me.close(animated: true, reason: "esc") } else if !isRepeat { me.takePhoto() }
            }
            return nil
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        keyTap = tap
        keyTapSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), keyTapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func removeKeyTap() {
        if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: false); CFMachPortInvalidate(keyTap) }
        if let keyTapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), keyTapSource, .commonModes) }
        keyTap = nil
        keyTapSource = nil
    }

    // MARK: Photo

    /// Saves the current camera image to ~/Pictures and shows a short
    /// confirmation in the selfie.
    func takePhoto() {
        guard isOpen, camera.state == .running, let model = manager.model else { return }
        let feedback = NotchSettings.shared[.photoFeedback]
        camera.capturePhoto(mirrored: NotchSettings.shared[.mirroredPreview]) { [weak self] url in
            if url != nil {
                SoundManager.play(.photo)
                if feedback {
                    withAnimation(.easeOut(duration: 0.05)) { model.flash = 1 }
                    withAnimation(.easeOut(duration: 0.45).delay(0.05)) { model.flash = 0 }
                }
            }
            self?.showSelfieToast(url == nil ? NotchToast(symbol: "exclamationmark.triangle.fill", text: "Unable to capture photo")
                                             : NotchToast(symbol: "checkmark.circle.fill", text: "Photo saved to Pictures"))
        }
    }

    private var toastGeneration = 0
    private func showSelfieToast(_ toast: NotchToast) {
        guard let model = manager.model else { return }
        toastGeneration += 1
        let generation = toastGeneration
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { model.selfieToast = toast }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard self?.toastGeneration == generation else { return }
            withAnimation(.easeIn(duration: 0.25)) { model.selfieToast = nil }
        }
    }

    private func removeMonitors() {
        removeKeyTap()
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
    }
}
