//
//  AppSwitcherTweak.swift
//  MacShift
//
//  Keeps the native ⌘⇥ switcher 100% intact (UI, animation, ⌘⇧⇥, ⌘Q inside
//  the switcher) and only adds one thing afterwards: when the app you switch
//  to has no visible window, its most recently minimized window is restored
//  and focused — instead of macOS activating an app with nothing on screen.
//
//  Implementation: one NSWorkspace activation observer. No event tap, no
//  keyboard monitor, no timers. Whether an activation came from ⌘⇥ is
//  derived from the system's last-input timestamps (CGEventSource).
//

import AppKit
import ApplicationServices

final class AppSwitcherTweak: Tweak {
    let id = "switcher.restoreMinimized"
    let requiresAccessibility = true
    private(set) var isRunning = false

    private var onlyWhenNoVisibleWindows = true
    private var observer: NSObjectProtocol?

    /// Not needed when MacShift's own window switcher replaces ⌘⇥: it
    /// restores exactly the window you pick.
    func isWanted(_ s: SettingsStore) -> Bool {
        s.switcherRestoreEnabled && !(s.windowSwitcherEnabled && s.windowSwitcherShortcut == .commandTab)
    }

    func apply(_ s: SettingsStore) {
        onlyWhenNoVisibleWindows = s.switcherOnlyWhenNoVisibleWindows
    }

    func start() {
        guard !isRunning else { return }
        WindowLedger.shared.retain()
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self?.activated(app)
        }
        isRunning = true
        Log.switcher.debug("started")
    }

    func stop() {
        guard isRunning else { return }
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        WindowLedger.shared.release()
        isRunning = false
        Log.switcher.debug("stopped")
    }

    private func activated(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.processIdentifier != getpid(), !app.isHidden else { return }

        // Cheap checks first; AX is only consulted for switcher activations.
        let state = CGEventSourceStateID.combinedSessionState
        let flags = CGEventSource.flagsState(state)
        var context = ActivationContext(
            commandHeld: flags.contains(.maskCommand),
            secondsSinceFlagsChanged: CGEventSource.secondsSinceLastEventType(state, eventType: .flagsChanged),
            secondsSinceMouseDown: CGEventSource.secondsSinceLastEventType(state, eventType: .leftMouseDown),
            secondsSinceKeyDown: CGEventSource.secondsSinceLastEventType(state, eventType: .keyDown),
            recentDockInteraction: WindowLedger.shared.recentDockInteraction(pid: app.processIdentifier, within: 1.0) != nil,
            visibleWindowCount: 0,
            minimizedWindowCount: 0
        )
        guard SwitcherRestorePlanner.isSwitcherActivation(context), !context.recentDockInteraction else {
            Log.switcher.debug("activation of \(app.bundleIdentifier ?? "?", privacy: .public) not from ⌘⇥: cmd=\(context.commandHeld) flags=\(context.secondsSinceFlagsChanged) mouse=\(context.secondsSinceMouseDown) key=\(context.secondsSinceKeyDown) dock=\(context.recentDockInteraction)")
            return
        }

        let pid = app.processIdentifier
        let census = WindowCensus(pid: pid)
        context.visibleWindowCount = census.visible.count
        context.minimizedWindowCount = census.minimized.count

        // No window at all (closed, not minimized): send the same "reopen"
        // request a Dock click sends. Apps that still have a window (e.g. on
        // another Space) ignore it, so nothing is duplicated.
        // Finder is excluded: switching to it without windows is how you
        // reach the desktop.
        if census.visible.isEmpty, census.minimized.isEmpty, app.bundleIdentifier != "com.apple.finder",
           let url = app.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            config.addsToRecentItems = false
            NSWorkspace.shared.openApplication(at: url, configuration: config)
            Log.switcher.debug("⌘⇥ to \(app.bundleIdentifier ?? "?", privacy: .public): no windows, reopened")
            return
        }
        guard SwitcherRestorePlanner.shouldRestore(context, onlyWhenNoVisibleWindows: onlyWhenNoVisibleWindows),
              let window = WindowLedger.shared.preferredWindowToRestore(pid: pid, among: census.minimized) else {
            return
        }
        let restored = AX.restore(window)
        Log.switcher.debug("⌘⇥ to \(app.bundleIdentifier ?? "?", privacy: .public): restored=\(restored)")
    }
}
