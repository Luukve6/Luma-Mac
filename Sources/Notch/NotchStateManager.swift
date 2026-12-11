//
//  NotchStateManager.swift
//  Luma
//
//  The notch's one state machine. Every source (media, lock state, volume
//  and brightness keys, AirPods, charging, the selfie mirror, hover and
//  clicks) only changes `state`; `render()` then resolves what the notch
//  shows (ActivityState's priority rules) and animates the single notch
//  surface from wherever it is on screen to the new shape. Temporary
//  activities lie on top of the lasting ones and expire by themselves, so
//  the notch always returns to the right state.
//
//  One window, created once and kept: it never closes between states (no
//  rebuild, no flicker). The compact music activity is always full width
//  around the notch, as in Alcove, also where menu titles reach the notch. While a shape changes the window is large enough
//  for both shapes; once the spring has settled it shrinks to the shape so
//  the menu bar around it stays clickable. Nothing polls: everything is
//  event-driven, and monitors exist only while they're needed.
//

import AppKit
import SwiftUI

final class NotchStateManager {
    static let shared = NotchStateManager()

    let media = MediaController.shared
    let camera = CameraMirror()
    private let airpods = AirPodsMonitor()
    private let charging = ChargingMonitor()
    private let lock = LockScreenManager.shared
    private let settings = SettingsStore.shared
    private let notch = NotchSettings.shared

    private(set) var model: IslandModel?
    private var panel: IslandPanel?
    private var lockSpace: LockScreenSpace?
    private var lockSpaceTried = false

    private(set) var state = ActivityState()
    private var pausedAt: Date?
    private var generations: [String: Int] = [:]
    private var settleGeneration = 0
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var lastTrackID: String?

    private init() {
        media.onChange = { [weak self] in self?.mediaChanged() }
        airpods.onConnect = { [weak self] info in self?.showTransient(.airpods(info), for: 3.5) }
        airpods.onBattery = { [weak self] info in self?.updateAirPods(info) }
        charging.onNotice = { [weak self] notice, level in
            guard let self, self.notch[.showCharging] else { return }
            self.showTransient(.battery(notice, level: level), for: notice == .lowBattery ? 4 : 3)
        }
        lock.onChange = { [weak self] locked in self?.lockChanged(locked) }
        let hud = SystemHUDController.shared
        hud.onVolume = { [weak self] in self?.showHUD(.volume) }
        hud.onBrightness = { [weak self] in self?.showHUD(.brightness) }
    }

    // MARK: Settings

    func apply() {
        if settings.islandMusic { media.start(downloadArtwork: settings.islandArtwork) } else { media.stop() }
        if settings.islandAirPods { airpods.start() } else { airpods.stop() }
        charging.start()
        lock.start()
        SystemHUDController.shared.apply()
        if !started {
            started = true
            observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.screenChanged()
            })
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.render()
            })
            if lock.isLocked { state.locked = notch[.showOnLockScreen] }
        }
        if let model, let g = makeGeometry() { model.geometry = g }
        render(force: true)
    }

    // MARK: Sources → state

    private func mediaChanged() {
        let trackID = media.track?.id
        if trackID != lastTrackID { lastTrackID = trackID }
        artworkChanged()
        if media.isPlaying { pausedAt = nil }
        else if pausedAt == nil, media.track != nil {
            pausedAt = Date()
            after(5.2, "paused") { [weak self] in self?.render() }
        }
        if media.track == nil { state.playerOpen = false; state.volumeRow = false }
        render()
    }

    private var hasMedia: Bool {
        guard settings.islandMusic, media.track != nil else { return false }
        if media.isPlaying { return true }
        if let pausedAt, Date().timeIntervalSince(pausedAt) < 5 { return true }
        return false
    }

    private func lockChanged(_ locked: Bool) {
        if locked {
            SelfieController.shared.close(animated: false)
            state.playerOpen = false
            state.volumeRow = false
            state.hud = nil
            state.toast = nil
            state.unlocking = false
            removeMonitors()
            guard notch[.showOnLockScreen] else { return }
            ensureLockSpace()
            if let panel { lockSpace?.add(panel) }
            state.locked = true
            model?.unlocked = false
            SoundManager.play(.lock)
            render()
        } else {
            let wasShowingLock = state.locked
            state.locked = false
            guard settings.islandUnlock || wasShowingLock else { render(); return }
            state.unlocking = true
            model?.unlocked = false
            render()
            SoundManager.play(.unlock)
            after(0.25, "unlockOpen") { [weak self] in
                withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { self?.model?.unlocked = true }
            }
            after(1.0, "unlocking") { [weak self] in
                self?.state.unlocking = false
                self?.render()
            }
        }
    }

    func showHUD(_ kind: HUDKind) {
        guard !state.locked else { return }
        state.hud = kind
        render()
        after(notch[.hudDuration], "hud") { [weak self] in
            self?.state.hud = nil
            self?.render()
        }
    }

    func showToast(_ toast: NotchToast, for seconds: Double = 2.2) {
        state.toast = toast
        render()
        after(seconds, "toast") { [weak self] in
            self?.state.toast = nil
            self?.render()
        }
    }

    private func showTransient(_ activity: NotchActivity, for seconds: Double) {
        state.transient = activity
        render()
        after(seconds, "transient") { [weak self] in
            self?.state.transient = nil
            self?.render()
        }
    }

    private func updateAirPods(_ info: AirPodsInfo) {
        guard case .airpods(let current) = state.transient, current.name == info.name else { return }
        state.transient = .airpods(info)
        render()
        after(2.5, "transient") { [weak self] in
            self?.state.transient = nil
            self?.render()
        }
    }

    func setSelfie(_ open: Bool) {
        guard state.selfieOpen != open else { return }
        state.selfieOpen = open
        if open { state.playerOpen = false; state.volumeRow = false; removeMonitors() }
        render()
    }

    // MARK: State → screen

    private func makeGeometry() -> IslandGeometry? {
        guard let layout = NotchScreen.layout(scale: 1) else { return nil }
        var g = IslandGeometry(notch: layout.notch, screenTop: layout.screenTop)
        g.metrics = notch.metrics
        return g
    }

    private func ensureModel() -> IslandModel? {
        if let model { return model }
        guard let geometry = makeGeometry() else { return nil }
        let model = IslandModel(geometry: geometry)
        model.onTap = { [weak self] in self?.tapped() }
        model.onOutput = { [weak self] in self?.toggleVolumeRow() }
        model.artwork = media.artwork
        self.model = model
        return model
    }

    private func ensurePanel(_ model: IslandModel) -> IslandPanel {
        if let panel { return panel }
        let panel = IslandPanel(model: model, media: media, camera: camera)
        self.panel = panel
        return panel
    }

    /// Resolves the state and animates the notch there.
    func render(force: Bool = false) {
        state.hasMedia = hasMedia
        let target = state.resolved
        guard let model = ensureModel() else { return }
        if let g = makeGeometry(), g != model.geometry {
            withAnimation(NotchAnimation.reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.9)) { model.geometry = g }
        }
        let alwaysNotch = settings.islandAlwaysNotch
        let panel = ensurePanel(model)
        let style = model.geometry.compactStyle
        let fromShape = panel.isVisible ? model.activity.shape(style) : .collapsed
        let toShape = target.shape(style)

        if target == .idle && !alwaysNotch && !state.locked {
            guard panel.isVisible else { return }
            if model.activity != .idle || force { animate(model, panel, to: .idle, from: fromShape, toShape: .collapsed) }
            let generation = settleGeneration
            after(0.8, "hide") { [weak self] in
                guard let self, self.settleGeneration == generation, self.state.resolved == .idle else { return }
                self.panel?.orderOut(nil)
            }
            return
        }
        guard force || !panel.isVisible || model.activity != target || model.size != model.geometry.size(toShape) else { return }

        if !panel.isVisible {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                model.activity = .idle
                model.setShape(.collapsed)
            }
            panel.setFrame(model.geometry.frame(around: [.collapsed, toShape]), display: false)
            panel.orderFrontRegardless()
            if notch[.showOnLockScreen] { ensureLockSpace(); lockSpace?.add(panel) }
            // Next run loop: SwiftUI has drawn the collapsed notch, so the
            // first transition starts from the notch itself.
            DispatchQueue.main.async { [weak self] in
                self?.animate(model, panel, to: target, from: .collapsed, toShape: toShape)
            }
        } else {
            animate(model, panel, to: target, from: fromShape, toShape: toShape)
        }
        if target.isPlayer != audioUser {
            audioUser = target.isPlayer
            if audioUser { SystemAudio.shared.start() } else { SystemAudio.shared.stop() }
        }
        if target.isPlayer { installMonitors() } else { removeMonitors() }
    }
    private var audioUser = false

    private func animate(_ model: IslandModel, _ panel: IslandPanel, to target: NotchActivity,
                         from fromShape: IslandShape, toShape: IslandShape) {
        settleGeneration += 1
        let generation = settleGeneration
        // Room for the shape on screen now, the target and any overshoot.
        let current = panel.frame
        let needed = model.geometry.frame(around: [fromShape, toShape])
        panel.setFrame(current.union(needed), display: false)
        let animation = NotchAnimation.shape(from: fromShape, to: toShape, geometry: model.geometry)
        let to = model.geometry.size(toShape)
        let from = model.size
        let grows = to.width > from.width + 1 && to.height > from.height + 20
        let shrinks = to.width < from.width - 1 && to.height < from.height - 20
        if NotchAnimation.reduceMotion || !(grows || shrinks) {
            withAnimation(animation) {
                model.activity = target
                model.setShape(toShape)
            }
        } else if grows {
            // As Alcove: first a little wider on both sides, then down
            // (and the rest of the width) in one spring.
            let nudge = min(28, (to.width - from.width) * 0.3)
            withAnimation(NotchAnimation.nudge) {
                model.activity = target
                model.width = from.width + nudge
                model.height = from.height + 3
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + NotchAnimation.nudgeDelay) { [weak self] in
                guard self?.settleGeneration == generation else { return }
                withAnimation(animation) { model.setShape(toShape) }
            }
        } else {
            // Back: up first, then in from both sides.
            withAnimation(animation) {
                model.activity = target
                model.height = to.height
                model.radius = model.geometry.radius(toShape)
                model.ear = model.geometry.ear(toShape)
                model.width = to.width + min(28, (from.width - to.width) * 0.3)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + NotchAnimation.nudgeDelay * 1.6) { [weak self] in
                guard self?.settleGeneration == generation else { return }
                withAnimation(NotchAnimation.nudge) { model.setShape(toShape) }
            }
        }
        // Once settled, shrink the window to the shape.
        after(NotchAnimation.reduceMotion ? 0.3 : 1.0, "settle") { [weak self] in
            guard let self, self.settleGeneration == generation, let panel = self.panel else { return }
            panel.setFrame(model.geometry.tightFrame(toShape), display: false)
        }
    }

    private func screenChanged() {
        // A different display: rebuild the window there, keep the state.
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        model = nil
        after(0.5, "screen") { [weak self] in
            self?.render(force: true)
        }
    }

    private func ensureLockSpace() {
        guard !lockSpaceTried else { return }
        lockSpaceTried = true
        lockSpace = LockScreenSpace()
        if let panel { lockSpace?.add(panel) }
    }

    /// A new cover turns in like a card: the old one to its edge, the new
    /// one from the other edge.
    private func artworkChanged() {
        guard let model else { return }
        let new = media.artwork
        guard new !== model.artwork else { return }
        guard model.activity != .idle, model.artwork != nil, new != nil, !NotchAnimation.reduceMotion else {
            model.artwork = new
            return
        }
        withAnimation(.easeIn(duration: 0.16)) { model.artFlip = 90 }
        after(0.16, "flip") { [weak self] in
            guard let self else { return }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                model.artwork = self.media.artwork
                model.artFlip = -90
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { model.artFlip = 0 }
        }
    }

    // MARK: Timers

    /// One pending action per name: scheduling again replaces it.
    private func after(_ seconds: Double, _ name: String, _ action: @escaping () -> Void) {
        let generation = (generations[name] ?? 0) + 1
        generations[name] = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.generations[name] == generation else { return }
            action()
        }
    }

    // MARK: Hover and clicks

    private func canOpenPlayer(from activity: NotchActivity) -> Bool {
        guard settings.islandMusic, media.track != nil, !state.locked, !state.selfieOpen else { return false }
        return activity == .music || activity == .idle
    }

    /// Pointer on the notch: the player opens after a short pause (so
    /// passing through doesn't open it).
    /// Only the visible notch counts: the window around it is larger while
    /// shapes change, and its transparent part must not react.
    private var pointerOnNotch: Bool {
        guard let model else { return false }
        let shape = model.activity.shape(model.geometry.compactStyle)
        return model.geometry.islandRect(shape).insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }
    private var hoverPending = false

    func hover(_ inside: Bool) {
        guard inside, pointerOnNotch else {
            if hoverPending { generations["hoverOpen", default: 0] += 1; hoverPending = false }
            return
        }
        guard !hoverPending, notch[.openOnHover], let model, canOpenPlayer(from: model.activity) else { return }
        hoverPending = true
        after(notch[.hoverOpenDelay], "hoverOpen") { [weak self] in
            guard let self else { return }
            self.hoverPending = false
            guard self.pointerOnNotch, let model = self.model, self.canOpenPlayer(from: model.activity) else { return }
            self.state.playerOpen = true
            self.render()
        }
    }

    /// While the player is open: closes it a moment after the pointer has
    /// left it (checked on mouse moves, only while the player is open).
    private func pointerMoved() {
        guard state.playerOpen, notch[.closeOnLeave], let model, !OutputMenu.isShowing else { return }
        let shape = model.activity.shape(model.geometry.compactStyle)
        let inside = model.geometry.islandRect(shape).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        if inside { generations["leave", default: 0] += 1; leavePending = false; return }
        guard !leavePending else { return }
        leavePending = true
        after(notch[.hoverCloseDelay], "leave") { [weak self] in
            self?.leavePending = false
            if !OutputMenu.isShowing { self?.collapsePlayer() }
        }
    }
    private var leavePending = false

    private func tapped() {
        guard let model else { return }
        if canOpenPlayer(from: model.activity) { state.playerOpen = true; render() }
    }

    private func toggleVolumeRow() {
        guard state.playerOpen else { return }
        state.volumeRow.toggle()
        render()
    }

    private func collapsePlayer() {
        guard state.playerOpen else { return }
        state.playerOpen = false
        state.volumeRow = false
        render()
    }

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            self?.collapsePlayer()
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] _ in
            self?.pointerMoved()
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { [weak self] event in
            self?.pointerMoved()
            return event
        }) { monitors.append(m) }
        // Clicks in Luma's own windows outside the notch close it too.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self, let model = self.model else { return event }
            let shape = model.activity.shape(model.geometry.compactStyle)
            if !model.geometry.islandRect(shape).contains(NSEvent.mouseLocation),
               event.window is IslandPanel || event.window?.className.contains("Menu") == false {
                self.collapsePlayer()
            }
            return event
        }) { monitors.append(m) }
    }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    var panelWindow: NSWindow? { panel }
}

/// Takes the first click (Luma is never the active app) and reports the
/// pointer entering and leaving the notch window.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    var onHover: (Bool) -> Void = { _ in }
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    var onPointer: (CGPoint?) -> Void = { _ in }

    /// The pointer in top-left view coordinates (SwiftUI's global space).
    private func point(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return isFlipped ? p : CGPoint(x: p.x, y: bounds.height - p.y)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard event.trackingArea === area else { return }
        onHover(true)
        onPointer(point(event))
    }
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard event.trackingArea === area else { return }
        onHover(false)
        onPointer(nil)
    }
    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onHover(true)
        onPointer(point(event))
    }
    override func mouseDragged(with event: NSEvent) {
        super.mouseDragged(with: event)
        onPointer(point(event))
    }
}

/// Borderless, transparent, non-activating: it never takes focus or key
/// status, so ⌘⇥, ⌘W and every other shortcut keep going to the front app.
final class IslandPanel: NSPanel {
    init(model: IslandModel, media: MediaController, camera: CameraMirror) {
        super.init(contentRect: model.geometry.tightFrame(.collapsed), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        acceptsMouseMovedEvents = true
        let host = IslandHostingView(rootView: IslandView(model: model, media: media, camera: camera))
        host.autoresizingMask = [.width, .height]
        host.onHover = { inside in NotchStateManager.shared.hover(inside) }
        host.onPointer = { [weak model] point in model?.pointer(at: point) }
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
