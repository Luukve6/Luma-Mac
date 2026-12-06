//
//  DockClickTweak.swift
//  MacShift
//
//  Windows-taskbar behaviour for the original macOS Dock:
//    • click an inactive app  → macOS activates it (untouched)
//    • click the active app   → its active window is minimized (Genie effect)
//    • click again            → the last minimized window is restored
//
//  Based on WinDock (MIT, © 2026 L2M Group Ltd.), reworked:
//    • minimizes only the active window instead of every window,
//    • acts after mouse-up so the Dock's reopen event can't undo a minimize,
//    • restores at mouse-down so AppKit's reopen doesn't restore a 2nd window,
//    • ignores drags, long presses and modifier clicks (Dock menus, ⌘-click
//      reveal, ⌥-click hide-others keep working),
//    • only passive event monitors: the Dock and its events are never altered.
//

import AppKit
import ApplicationServices

final class DockClickTweak: Tweak {
    let id = "dock.clickToMinimize"
    let requiresAccessibility = true
    private(set) var isRunning = false

    private var minimizeEnabled = true
    private var restoreEnabled = true
    private var action: DockClickAction = .minimizeWindow

    private var downMonitor: Any?
    private var upMonitor: Any?
    private var cachedDock: NSRunningApplication?

    private struct PendingMinimize {
        let pid: pid_t
        let location: CGPoint
        let time: TimeInterval
    }
    private var pending: PendingMinimize?

    /// The window MacShift last minimized from the Dock, valid while its app
    /// stays frontmost. Cleared as soon as another app is activated.
    private var lastMinimized: (pid: pid_t, window: AXUIElement)?
    private var activationObserver: NSObjectProtocol?

    func isWanted(_ s: SettingsStore) -> Bool { s.dockClickToMinimize || s.dockRestoreOnClick }

    func apply(_ s: SettingsStore) {
        minimizeEnabled = s.dockClickToMinimize
        restoreEnabled = s.dockRestoreOnClick
        action = s.dockClickAction
    }

    func start() {
        guard !isRunning else { return }
        WindowLedger.shared.retain()
        downMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.mouseDown(event)
        }
        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            self?.mouseUp(event)
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != self?.lastMinimized?.pid { self?.lastMinimized = nil }
        }
        isRunning = true
        Log.dock.debug("started")
    }

    func stop() {
        guard isRunning else { return }
        if let downMonitor { NSEvent.removeMonitor(downMonitor) }
        if let upMonitor { NSEvent.removeMonitor(upMonitor) }
        downMonitor = nil
        upMonitor = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        pending = nil
        lastMinimized = nil
        cachedDock = nil
        WindowLedger.shared.release()
        isRunning = false
        Log.dock.debug("stopped")
    }

    // MARK: Events

    private func mouseDown(_ event: NSEvent) {
        pending = nil
        // ⌘/⌥/⌃/⇧-clicks have their own Dock meanings — leave them alone.
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let location = event.cgEvent?.location,   // Quartz: top-left origin
              Self.isNearScreenEdge(location),
              let app = dockApplication(at: location),
              app.processIdentifier != getpid() else { return }

        let pid = app.processIdentifier
        let census = WindowCensus(pid: pid)
        let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        var undoWindow: AXUIElement?
        if isFrontmost, let last = lastMinimized, last.pid == pid,
           census.minimized.contains(where: { CFEqual($0, last.window) }) {
            undoWindow = last.window
        }
        let snapshot = DockClickSnapshot(
            isFrontmost: isFrontmost,
            isHidden: app.isHidden,
            visibleWindowCount: census.visible.count,
            minimizedWindowCount: census.minimized.count,
            canUndoLastMinimize: undoWindow != nil
        )
        let decision = DockClickPlanner.decide(snapshot, minimizeEnabled: minimizeEnabled, restoreEnabled: restoreEnabled)
        Log.dock.debug("click \(app.bundleIdentifier ?? "?", privacy: .public) \(String(describing: snapshot), privacy: .public) → \(String(describing: decision), privacy: .public)")
        WindowLedger.shared.noteDockInteraction(pid: pid, kind: .click)

        switch decision {
        case .none:
            break
        case .restoreNow:
            let ledger = WindowLedger.shared
            lastMinimized = nil
            if let window = undoWindow ?? ledger.preferredWindowToRestore(pid: pid, among: census.minimized),
               AX.restore(window) {
                ledger.noteDockInteraction(pid: pid, kind: .restored)
            }
        case .minimizeAfterMouseUp:
            pending = PendingMinimize(pid: pid, location: location, time: event.timestamp)
        }
    }

    private func mouseUp(_ event: NSEvent) {
        guard let pending else { return }
        self.pending = nil
        guard let location = event.cgEvent?.location else { return }
        let distance = hypot(location.x - pending.location.x, location.y - pending.location.y)
        guard DockClickPlanner.isPlainClick(distance: distance, duration: event.timestamp - pending.time) else { return }

        // Give the Dock time to deliver its activate/reopen events first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.performMinimize(pid: pending.pid)
        }
    }

    private func performMinimize(pid: pid_t) {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              let app = NSRunningApplication(processIdentifier: pid) else { return }
        let ledger = WindowLedger.shared

        switch action {
        case .hideApp:
            if !AX.set(AX.app(pid), kAXHiddenAttribute, kCFBooleanTrue) { app.hide() }
            ledger.noteDockInteraction(pid: pid, kind: .minimized)

        case .minimizeWindow:
            let census = WindowCensus(pid: pid)
            // Minimize exactly one window: the one the user is working in.
            var target = census.visible.first
            if let active = AX.activeWindow(of: pid), census.visible.contains(where: { CFEqual($0, active) }) {
                target = active
            }
            guard let window = target else { return }
            if AX.minimize(window) {
                lastMinimized = (pid, window)
                ledger.pushMinimized(window, pid: pid)
                ledger.noteDockInteraction(pid: pid, kind: .minimized)
            }
        }
    }

    // MARK: Dock hit testing

    /// The Dock always touches a screen edge. Skipping clicks elsewhere means
    /// ordinary clicks never cost an AX round trip to the Dock.
    private static func isNearScreenEdge(_ quartzPoint: CGPoint) -> Bool {
        let primaryHeight = ScreenGeometry.primaryHeight
        let p = CGPoint(x: quartzPoint.x, y: primaryHeight - quartzPoint.y)   // → AppKit
        let band: CGFloat = 180
        for screen in NSScreen.screens where screen.frame.contains(p) {
            let f = screen.frame
            return p.y - f.minY < band || p.x - f.minX < band || f.maxX - p.x < band
        }
        return false
    }

    private func dockProcess() -> NSRunningApplication? {
        if let dock = cachedDock, !dock.isTerminated { return dock }
        cachedDock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first
        return cachedDock
    }

    /// The running application whose Dock tile is under `point`, if any.
    private func dockApplication(at point: CGPoint) -> NSRunningApplication? {
        guard let dock = dockProcess() else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AX.app(dock.processIdentifier), Float(point.x), Float(point.y), &hit) == .success,
              var element = hit else { return nil }

        // The hit may be a child of the tile (badge, label); walk up a little.
        for _ in 0..<3 {
            if AX.string(element, kAXSubroleAttribute) == "AXApplicationDockItem" {
                guard let url = AX.url(element, kAXURLAttribute)?.standardizedFileURL else { return nil }
                return NSWorkspace.shared.runningApplications.first {
                    $0.bundleURL?.standardizedFileURL == url && !$0.isTerminated
                }
            }
            guard let parent = AX.element(element, kAXParentAttribute) else { return nil }
            element = parent
        }
        return nil
    }
}
