//
//  IslandController.swift
//  MacShift
//
//  The notch island: Spotify's song as a small live activity around the
//  notch (click it for the full player), a pop-out when AirPods connect,
//  and a lock that opens when you unlock the Mac. Independent of the
//  tweaks, like Notch Mirror; while the mirror is open the island steps
//  aside.
//
//  Nothing is on screen and nothing runs while there is nothing to show:
//  the window exists only while a state is visible, and every source is
//  event-driven (Spotify's notifications, IOBluetooth, the unlock
//  notification). No hover detection.
//
//  Limits of public APIs, compared with apps like Alcove: no music from
//  other players than Spotify (the system-wide Now Playing API is
//  private), nothing on the lock screen (that needs private window-server
//  calls), and AirPods battery comes from system_profiler.
//

import AppKit
import SwiftUI

final class IslandController {
    static let shared = IslandController()

    let spotify = SpotifyBridge()
    private let airpods = AirPodsMonitor()
    private let settings = SettingsStore.shared
    private var model: IslandModel?
    private var panel: IslandPanel?

    private var suspended = false
    private var expanded = false
    private var volumeOpen = false
    private var flipGeneration = 0
    private var activity: IslandMode?
    private var activityGeneration = 0
    private var pausedAt: Date?
    private var renderGeneration = 0
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var started = false

    private init() {
        spotify.onChange = { [weak self] in self?.spotifyChanged() }
        airpods.onConnect = { [weak self] info in self?.showAirPods(info) }
        airpods.onBattery = { [weak self] info in self?.updateAirPods(info) }
    }

    // MARK: Settings

    func apply() {
        spotify.downloadArtwork = settings.islandArtwork
        if settings.islandMusic { spotify.start() } else { spotify.stop() }
        if settings.islandAirPods { airpods.start() } else { airpods.stop() }
        if !started {
            started = true
            let dnc = DistributedNotificationCenter.default()
            observers.append(dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                self?.showUnlock()
            })
            observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                self?.screenChanged()
            })
        }
        render()
    }

    /// Notch Mirror is opening (true) or has closed (false).
    func setSuspended(_ value: Bool) {
        guard suspended != value else { return }
        suspended = value
        if value {
            expanded = false
            removeMonitors()
            hideNow()
        } else {
            render()
        }
    }

    // MARK: Sources

    private var lastTrackID: String?

    private func spotifyChanged() {
        let trackID = spotify.track?.id
        if let trackID, let last = lastTrackID, trackID != last { trackChanged() }
        lastTrackID = trackID
        artworkChanged()
        if spotify.isPlaying { pausedAt = nil }
        else if pausedAt == nil, spotify.track != nil {
            pausedAt = Date()
            // A paused song stays a few seconds, then the island goes.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.2) { [weak self] in self?.render() }
        }
        if spotify.track == nil { expanded = false }
        render()
    }

    /// New song while the activity shows: like Alcove, the island pulls in
    /// (~33 pt a side) with its content blurred, then springs back.
    private func trackChanged() {
        guard let model, model.mode == .music, activity == nil else { return }
        let full = model.geometry.size(.music)
        withAnimation(.easeOut(duration: 0.18)) {
            model.size = CGSize(width: full.width - 66, height: full.height)
            model.contentOpacity = 0.15
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self, self.model?.mode == .music else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) { model.size = full }
            withAnimation(.easeOut(duration: 0.3).delay(0.08)) { model.contentOpacity = 1 }
        }
    }

    /// A new cover turns in like a card: the old one to its edge, the new
    /// one from the other edge.
    private func artworkChanged() {
        guard let model else { return }
        let new = spotify.artwork
        guard new !== model.artwork else { return }
        guard model.mode != .hidden, model.artwork != nil, new != nil else { model.artwork = new; return }
        flipGeneration += 1
        let generation = flipGeneration
        withAnimation(.easeIn(duration: 0.16)) { model.artFlip = 90 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in
            guard let self, self.flipGeneration == generation else { return }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                model.artwork = self.spotify.artwork
                model.artFlip = -90
            }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.82)) { model.artFlip = 0 }
        }
    }

    private func toggleVolume() {
        guard expanded else { return }
        volumeOpen.toggle()
        render()
    }

    private func showUnlock() {
        guard settings.islandUnlock else { return }
        model?.unlocked = false
        if model == nil { _ = ensureModel() }
        model?.unlocked = false
        showActivity(.unlock, for: 1.9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            guard let self, self.activity == .unlock else { return }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { self.model?.unlocked = true }
        }
    }

    private func showAirPods(_ info: AirPodsInfo) {
        guard settings.islandAirPods else { return }
        showActivity(.airpods(info), for: 3.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in self?.model?.bounce += 1 }
    }

    private func updateAirPods(_ info: AirPodsInfo) {
        guard case .airpods(let current) = activity, current.name == info.name else { return }
        activity = .airpods(info)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { model?.mode = .airpods(info) }
        extendActivity(by: 2.5)
    }

    private func showActivity(_ mode: IslandMode, for seconds: Double) {
        activity = mode
        activityGeneration += 1
        let generation = activityGeneration
        render()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.activityGeneration == generation else { return }
            self.activity = nil
            self.render()
        }
    }

    private func extendActivity(by seconds: Double) {
        guard let activity else { return }
        activityGeneration += 1
        let generation = activityGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.activityGeneration == generation, self.activity == activity else { return }
            self.activity = nil
            self.render()
        }
    }

    // MARK: State → screen

    private var desiredMode: IslandMode {
        if suspended { return .hidden }
        if let activity { return activity }
        guard settings.islandMusic, spotify.track != nil else { return .hidden }
        if expanded { return volumeOpen ? .musicVolume : .musicExpanded }
        if spotify.isPlaying { return .music }
        if let pausedAt, Date().timeIntervalSince(pausedAt) < 5 { return .music }
        return .hidden
    }

    private func geometry() -> IslandGeometry? {
        guard let layout = NotchScreen.layout(scale: 1) else { return nil }
        return IslandGeometry(notch: layout.notch, screenTop: layout.screenTop)
    }

    private func ensureModel() -> IslandModel? {
        guard let geometry = geometry() else { return nil }
        if let model { model.geometry = geometry; return model }
        let model = IslandModel(geometry: geometry)
        model.onTap = { [weak self] in self?.tapped() }
        model.onOutput = { [weak self] in self?.toggleVolume() }
        model.artwork = spotify.artwork
        self.model = model
        return model
    }

    private func render() {
        let target = desiredMode
        if target == .hidden {
            if settings.islandAlwaysNotch { showIdleNotch() } else { collapseAndHide() }
            return
        }
        guard let model = ensureModel() else { return }
        let panel = self.panel ?? IslandPanel(model: model, spotify: spotify)
        self.panel = panel
        let wasVisible = panel.isVisible && model.mode != .hidden
        guard !wasVisible || model.mode != target else { return }
        renderGeneration += 1
        let generation = renderGeneration

        panel.setFrame(model.geometry.maxFrame, display: false)
        if !wasVisible {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                model.setShape(.collapsed)
                model.contentOpacity = 0
                model.mode = target
            }
            panel.orderFrontRegardless()
            grow(model, to: target)
        } else if model.mode.isPlayer && target.isPlayer {
            // Volume row in or out: the player stays, only the height springs.
            withAnimation(.spring(response: 0.42, dampingFraction: 0.8)) {
                model.mode = target
                model.setShape(target.shape)
            }
        } else {
            // Fade the old content, morph the shape, bring the new content in.
            withAnimation(.easeOut(duration: 0.12)) { model.contentOpacity = 0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                guard let self, self.renderGeneration == generation else { return }
                var t = Transaction(); t.disablesAnimations = true
                withTransaction(t) { model.mode = target }
                self.grow(model, to: target)
            }
        }
        if target.isPlayer { installMonitors(); model.audio.start() } else { removeMonitors(); model.audio.stop() }
        // Once the spring has settled, shrink the window to the island so
        // the rest of the menu bar stays clickable.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.renderGeneration == generation, let panel = self.panel, model.mode == target else { return }
            panel.setFrame(model.geometry.tightFrame(target.shape), display: false)
        }
    }

    private func grow(_ model: IslandModel, to target: IslandMode) {
        let shape = target.shape
        let big = target.isPlayer
        withAnimation(big ? .spring(response: 0.48, dampingFraction: 0.78) : .spring(response: 0.4, dampingFraction: 0.74)) {
            model.setShape(shape)
        }
        withAnimation(.easeOut(duration: 0.28).delay(big ? 0.14 : 0.1)) { model.contentOpacity = 1 }
    }

    /// Nothing to show but the notch itself: a black notch stays (drawn
    /// over the real one, or as a virtual one on screens without).
    private func showIdleNotch() {
        removeMonitors()
        model?.audio.stop()
        guard let model = ensureModel() else { return }
        let panel = self.panel ?? IslandPanel(model: model, spotify: spotify)
        self.panel = panel
        if panel.isVisible && model.mode != .hidden {
            collapseAndHide(keepNotch: true)
            return
        }
        guard !panel.isVisible else { return }
        renderGeneration += 1
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            model.mode = .hidden
            model.setShape(.collapsed)
            model.contentOpacity = 0
        }
        panel.setFrame(model.geometry.tightFrame(.collapsed), display: false)
        panel.orderFrontRegardless()
    }

    private func collapseAndHide(keepNotch: Bool = false) {
        removeMonitors()
        model?.audio.stop()
        if !keepNotch, model?.mode == .hidden { panel?.orderOut(nil); return }   // idle notch switched off
        guard let model, let panel, panel.isVisible, model.mode != .hidden else { return }
        renderGeneration += 1
        let generation = renderGeneration
        panel.setFrame(model.geometry.maxFrame, display: false)
        withAnimation(.easeOut(duration: 0.18)) { model.contentOpacity = 0 }
        withAnimation(.smooth(duration: 0.5).delay(0.08)) { model.setShape(.collapsed) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, self.renderGeneration == generation else { return }
            model.mode = .hidden
            if keepNotch { self.panel?.setFrame(model.geometry.tightFrame(.collapsed), display: false) }
            else { self.panel?.orderOut(nil) }
        }
    }

    private func hideNow() {
        renderGeneration += 1
        model?.mode = .hidden
        model?.setShape(.collapsed)
        model?.contentOpacity = 0
        panel?.orderOut(nil)
    }

    private func screenChanged() {
        hideNow()
        model = nil
        panel?.contentView = nil
        panel = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.render() }
    }

    // MARK: Hover

    private var hoverGeneration = 0

    /// Pointer on the island: the player opens after a short pause (so
    /// passing through doesn't open it); off it, the player closes again.
    func hover(_ inside: Bool) {
        hoverGeneration += 1
        let generation = hoverGeneration
        guard let model else { return }
        if inside {
            guard canOpenPlayer(from: model.mode) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                guard let self, self.hoverGeneration == generation, let mode = self.model?.mode, self.canOpenPlayer(from: mode) else { return }
                self.expanded = true
                self.render()
            }
        }
    }

    /// While the player is open: closes it 0.35 s after the pointer has
    /// left it (tracking areas miss the exit when the window resizes under
    /// the pointer, so the position is checked on mouse moves instead —
    /// only while the player is open).
    private func pointerMoved() {
        guard expanded, let model, !OutputMenu.isShowing else { return }
        let inside = model.geometry.islandRect(model.mode.shape).insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation)
        if inside { leaveGeneration += 1; leavePending = false; return }
        guard !leavePending else { return }
        leavePending = true
        leaveGeneration += 1
        let generation = leaveGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.leaveGeneration == generation else { return }
            self.leavePending = false
            if !OutputMenu.isShowing { self.collapsePlayer() }
        }
    }

    private var leaveGeneration = 0
    private var leavePending = false

    // MARK: Clicks

    private func tapped() {
        guard let model else { return }
        if canOpenPlayer(from: model.mode) { expanded = true; render() }
    }

    /// From the activity, or from the idle notch while a song is paused.
    private func canOpenPlayer(from mode: IslandMode) -> Bool {
        mode == .music || (mode == .hidden && settings.islandMusic && spotify.track != nil && activity == nil && !suspended)
    }

    private func collapsePlayer() {
        guard expanded else { return }
        expanded = false
        volumeOpen = false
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
        // Clicks in MacShift's own windows, including the island's margin.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] event in
            guard let self, let model = self.model else { return event }
            if !model.geometry.islandRect(model.mode.shape).contains(NSEvent.mouseLocation),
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
}

/// Takes the first click (MacShift is never active) and reports the
/// pointer entering and leaving the island's window — which is sized to
/// the island itself once it has settled.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    var onHover: (Bool) -> Void = { _ in }
    private var area: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area { removeTrackingArea(area) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        self.area = area
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
}

final class IslandPanel: NSPanel {
    init(model: IslandModel, spotify: SpotifyBridge) {
        super.init(contentRect: model.geometry.maxFrame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        let host = IslandHostingView(rootView: IslandView(model: model, spotify: spotify))
        host.autoresizingMask = [.width, .height]
        host.onHover = { inside in IslandController.shared.hover(inside) }
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
