//
//  PermissionMonitor.swift
//  MacShift
//
//  Tracks the Accessibility (TCC) grant without polling:
//    • the system posts "com.apple.accessibility.api" (distributed) whenever
//      the Accessibility list changes,
//    • plus re-checks on app activation, wake, and when Settings opens.
//  When the grant disappears, dependent tweaks are stopped immediately —
//  most importantly the event tap, which must not outlive the permission.
//

import AppKit
import ApplicationServices
import Combine

final class PermissionMonitor: ObservableObject {
    static let shared = PermissionMonitor()

    @Published private(set) var accessibilityGranted = AXIsProcessTrusted()
    /// Only needed for window previews in the window switcher.
    @Published private(set) var screenRecordingGranted = CGPreflightScreenCaptureAccess()

    var onChange: ((Bool) -> Void)?

    private var tokens: [NSObjectProtocol] = []
    private var distributedToken: NSObjectProtocol?

    func start() {
        distributedToken = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            // TCC updates the grant slightly after posting; check twice.
            self?.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self?.refresh() }
        }
        let ws = NSWorkspace.shared.notificationCenter
        tokens.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
        tokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        })
    }

    func refresh() {
        let screen = CGPreflightScreenCaptureAccess()
        if screen != screenRecordingGranted { screenRecordingGranted = screen }
        let now = AXIsProcessTrusted()
        guard now != accessibilityGranted else { return }
        accessibilityGranted = now
        Log.permissions.info("accessibility granted=\(now)")
        onChange?(now)
    }

    /// Shows the system prompt (adds MacShift to the list) and opens the pane.
    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openAccessibilitySettings()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Adds MacShift to the Screen Recording list (system prompt, once) and
    /// opens the pane. macOS applies a new grant after MacShift restarts.
    func requestScreenRecording() {
        if !CGRequestScreenCaptureAccess() {
            openScreenRecordingSettings()
        }
        refresh()
    }

    func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
