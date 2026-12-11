//
//  NotchMirrorController.swift
//  MacShift
//
//  Notch Mirror: a camera mirror that grows out of the notch, opened by hand
//  from its own menu bar icon (or a shortcut). Independent of the tweaks:
//  its own status item, its own window, its own settings; it does not go
//  through TweakManager, so "Pause all tweaks" and Accessibility don't stop
//  it, and a problem here can't affect the tweaks.
//
//  It never claims the notch: no hover detection, no window at all while
//  closed, nothing running. Opening creates the camera session and the
//  island; closing collapses the island back into the notch, removes the
//  window from screen and releases the camera.
//

import AppKit
import SwiftUI

final class NotchMirrorController: NSObject {
    static let shared = NotchMirrorController()

    private let settings = SettingsStore.shared
    private let camera = CameraMirror()
    private var model: NotchMirrorModel?
    private var panel: NotchMirrorPanel?
    private var statusItem: NSStatusItem?
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private lazy var hotKey = GlobalHotKey { [weak self] in self?.toggle() }
    private var registeredHotKey: (Int, Int)?

    private(set) var isOpen = false
    private var keyTap: CFMachPort?
    private var keyTapSource: CFRunLoopSource?
    /// Invalidates a pending hide when the mirror reopens during closing.
    private var hideGeneration = 0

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
        model?.mirrored = settings.notchMirrorMirrored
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
            button.toolTip = "Notch Mirror"
        }
        statusItem = item
        refreshIcon()
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    private func refreshIcon() {
        let image = NSImage(systemSymbolName: isOpen ? "camera.fill" : "camera", accessibilityDescription: "Notch Mirror")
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
    /// click outside MacShift. Such a press is left to the icon's own
    /// action (toggle), which follows on mouse-up.
    private var pointerOnIcon: Bool {
        guard let frame = statusItem?.button?.window?.frame else { return false }
        return frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    private var timeScale: Double { 1 / min(2.5, max(0.4, settings.notchMirrorSpeed)) }

    func open() {
        guard settings.notchMirrorEnabled, !isOpen,
              let layout = NotchScreen.layout(scale: CGFloat(min(1.6, max(0.6, settings.notchMirrorSize)))) else { return }
        isOpen = true
        refreshIcon()
        IslandController.shared.setSuspended(true)   // the mirror takes the notch
        Log.core.debug("notch mirror open: notch=\(String(describing: layout.notch), privacy: .public) physical=\(layout.hasPhysicalNotch) panel=\(String(describing: layout.panelFrame), privacy: .public)")

        let model = self.model ?? NotchMirrorModel(layout: layout)
        model.layout = layout
        model.collapse()
        model.mirrored = settings.notchMirrorMirrored
        model.isActive = true
        hideGeneration += 1
        model.onBackgroundClick = { [weak self] in self?.close(animated: true, reason: "background") }
        self.model = model
        let panel = self.panel ?? NotchMirrorPanel(model: model, camera: camera)
        self.panel = panel
        panel.setFrame(layout.panelFrame, display: false)
        panel.orderFrontRegardless()

        camera.stop()    // a session from a close still fading out
        camera.start()
        installMonitors()

        // Dynamic Island motion: wider first, then taller, on springs, with
        // the camera fading in as the island reaches its size.
        let k = timeScale
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.32 * k, dampingFraction: 0.72)) {
                model.size = layout.wideSize
                model.ear = NotchLayout.earExpanded
                model.bottomRadius = min(layout.expandedBottomRadius, layout.notch.height / 2)
            }
            withAnimation(.spring(response: 0.42 * k, dampingFraction: 0.76).delay(0.1 * k)) {
                model.size = layout.expandedSize
                model.bottomRadius = layout.expandedBottomRadius
            }
            withAnimation(.easeOut(duration: 0.24 * k).delay(0.22 * k)) {
                model.contentOpacity = 1
            }
        }
    }

    func close(animated: Bool, reason: String = "") {
        guard isOpen else { return }
        Log.core.debug("notch mirror close: \(reason, privacy: .public)")
        isOpen = false
        refreshIcon()
        removeMonitors()
        guard let model, let panel else { camera.stop(); IslandController.shared.setSuspended(false); return }
        hideGeneration += 1
        let generation = hideGeneration
        let hide = { [weak self] in
            guard let self, !self.isOpen, self.hideGeneration == generation else { return }
            model.isActive = false
            model.collapse()
            panel.orderOut(nil)
            // Release the window, its views and the camera stack's buffers:
            // a closed mirror should leave nothing behind.
            panel.contentView = nil
            self.panel = nil
            self.model = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { _ = malloc_zone_pressure_relief(nil, 0) }
            IslandController.shared.setSuspended(false)
        }
        guard animated else { camera.stop(); hide(); return }
        // Reverse, Dynamic Island style: the image softens and sinks away,
        // the island draws up into a pill, then the pill narrows back into
        // the notch. Critically damped springs ("smooth") that overlap, so
        // the shape never stops between the two phases.
        let layout = model.layout
        let k = timeScale
        withAnimation(.easeOut(duration: 0.22 * k)) { model.contentOpacity = 0 }
        withAnimation(.smooth(duration: 0.5 * k).delay(0.04 * k)) {
            model.size = layout.wideSize
            model.bottomRadius = min(layout.expandedBottomRadius, layout.notch.height / 2)
        }
        withAnimation(.smooth(duration: 0.55 * k).delay(0.2 * k)) {
            model.size = layout.collapsedSize
            model.ear = NotchLayout.earCollapsed
            model.bottomRadius = layout.collapsedBottomRadius
        }
        // The camera stops once the image has faded (no black frame while
        // it is still visible); the window goes once the island is back in
        // the notch. Fixed times, not animation completions: completions
        // can be skipped when an animation is interrupted, and neither the
        // camera nor a hidden panel may linger.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22 * k) { [weak self] in
            guard let self, !self.isOpen else { return }
            self.camera.stop()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85 * k, execute: hide)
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
        // these two keys away from the front app while the mirror is open;
        // without Accessibility, a passive monitor still closes on Esc.
        if !installKeyTap(), let m = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53 { self?.close(animated: true, reason: "global esc") }
        }) { monitors.append(m) }
        // Clicks in MacShift's own windows (Settings) close it too — except
        // on the mirror itself and on its menu bar icon, which toggles.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self else { return event }
            if event.window !== self.panel && event.window !== self.statusItem?.button?.window {
                self.close(animated: true, reason: "local click")
            }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard let self, self.isOpen else { return event }
            let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
            if event.keyCode == 53 { self.close(animated: true, reason: "esc"); return nil }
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
            let me = Unmanaged<NotchMirrorController>.fromOpaque(refcon).takeUnretainedValue()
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
    /// confirmation in the island.
    func takePhoto() {
        Log.core.debug("notch mirror photo requested, camera=\(String(describing: self.camera.state), privacy: .public)")
        guard isOpen, camera.state == .running, let model else { return }
        camera.capturePhoto(mirrored: settings.notchMirrorMirrored) { [weak model] url in
            guard let model else { return }
            if url != nil {
                withAnimation(.easeOut(duration: 0.05)) { model.flash = 1 }
                withAnimation(.easeOut(duration: 0.45).delay(0.05)) { model.flash = 0 }
            }
            model.showToast(url == nil ? "Could not save photo" : "Photo saved to Pictures")
            if let url { Log.core.debug("notch mirror photo: \(url.lastPathComponent, privacy: .public)") }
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
