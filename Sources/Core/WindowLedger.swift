//
//  WindowLedger.swift
//  MacShift
//
//  Shared memory between the Dock and App Switcher tweaks:
//
//  * which window of each app was minimized most recently (so a restore
//    brings back the "last used" window instead of an arbitrary one), and
//  * when MacShift itself last acted on an app from a Dock click (so the
//    App Switcher tweak never undoes a Dock minimize in the same instant —
//    the race behind "the window opens again right after minimizing").
//
//  Minimize order is learned from AXObserver notifications. Observers are
//  attached lazily, only to apps the user actually activates, and are torn
//  down when the app quits or when no tweak needs them any more.
//

import AppKit
import ApplicationServices

final class WindowLedger {
    static let shared = WindowLedger()

    // MARK: Dock interaction timestamps

    private var dockInteraction: [pid_t: (date: Date, kind: DockInteractionKind)] = [:]

    enum DockInteractionKind { case click, minimized, restored, windowSwitcher }

    func noteDockInteraction(pid: pid_t, kind: DockInteractionKind) {
        dockInteraction[pid] = (Date(), kind)
    }

    /// Whether a Dock interaction for `pid` happened within `interval`.
    func recentDockInteraction(pid: pid_t, within interval: TimeInterval) -> DockInteractionKind? {
        guard let entry = dockInteraction[pid], Date().timeIntervalSince(entry.date) <= interval else { return nil }
        return entry.kind
    }

    // MARK: Minimize history

    /// Most recently minimized windows per process, newest last.
    private var minimizedStack: [pid_t: [AXUIElement]] = [:]
    private var observers: [pid_t: AXObserver] = [:]
    private var terminationObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var clients = 0

    /// Called by tweaks that need minimize history. Reference counted so the
    /// ledger stops observing when the last interested tweak stops.
    func retain() {
        clients += 1
        guard clients == 1 else { return }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.forget(pid: app.processIdentifier)
        }
        // Learn minimize order for every app the user works in. Attaching on
        // activation (not launch) keeps observers to apps that matter.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.activationPolicy == .regular else { return }
            self?.observe(pid: app.processIdentifier)
        }
        if let front = NSWorkspace.shared.frontmostApplication, front.activationPolicy == .regular {
            observe(pid: front.processIdentifier)
        }
    }

    func release() {
        clients = max(0, clients - 1)
        guard clients == 0 else { return }
        if let terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver) }
        terminationObserver = nil
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        for pid in Array(observers.keys) { detach(pid: pid) }
        minimizedStack.removeAll()
        dockInteraction.removeAll()
    }

    /// Starts listening to minimize/restore notifications of `pid` if not yet.
    func observe(pid: pid_t) {
        guard clients > 0, observers[pid] == nil, AX.isTrusted, pid != getpid() else { return }
        var observer: AXObserver?
        guard AXObserverCreate(pid, WindowLedger.callback, &observer) == .success, let observer else { return }
        let appElement = AX.app(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let a = AXObserverAddNotification(observer, appElement, kAXWindowMiniaturizedNotification as CFString, refcon)
        let b = AXObserverAddNotification(observer, appElement, kAXWindowDeminiaturizedNotification as CFString, refcon)
        guard a == .success || b == .success else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer
    }

    private func detach(pid: pid_t) {
        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func forget(pid: pid_t) {
        detach(pid: pid)
        minimizedStack[pid] = nil
        dockInteraction[pid] = nil
    }

    private static let callback: AXObserverCallback = { _, element, notification, refcon in
        guard let refcon else { return }
        let ledger = Unmanaged<WindowLedger>.fromOpaque(refcon).takeUnretainedValue()
        guard let pid = AX.pid(of: element) else { return }
        if (notification as String) == kAXWindowMiniaturizedNotification {
            ledger.pushMinimized(element, pid: pid)
        } else {
            ledger.removeMinimized(element, pid: pid)
        }
    }

    func pushMinimized(_ window: AXUIElement, pid: pid_t) {
        var stack = minimizedStack[pid, default: []]
        stack.removeAll { CFEqual($0, window) }
        stack.append(window)
        if stack.count > 32 { stack.removeFirst(stack.count - 32) }
        minimizedStack[pid] = stack
    }

    private func removeMinimized(_ window: AXUIElement, pid: pid_t) {
        minimizedStack[pid]?.removeAll { CFEqual($0, window) }
    }

    /// The window to bring back: the most recently minimized one that is
    /// still minimized, otherwise the app's own focused/main choice, otherwise
    /// the first minimized window in the app's window list.
    func preferredWindowToRestore(pid: pid_t, among minimized: [AXUIElement]) -> AXUIElement? {
        guard !minimized.isEmpty else { return nil }
        if let stack = minimizedStack[pid] {
            for window in stack.reversed() where minimized.contains(where: { CFEqual($0, window) }) {
                return window
            }
        }
        if let active = AX.activeWindow(of: pid), minimized.contains(where: { CFEqual($0, active) }) {
            return active
        }
        return minimized.first
    }

    var observedProcessCount: Int { observers.count }
}
