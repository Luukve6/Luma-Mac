//
//  TweakManager.swift
//  MacShift
//
//  The central lifecycle manager. It owns every tweak and is the only place
//  that starts or stops them, by reconciling three inputs:
//    settings (wanted?) × global pause × Accessibility permission.
//  Adding a tweak = implement `Tweak` and append it to `tweaks`.
//

import AppKit
import Combine

final class TweakManager: ObservableObject {
    static let shared = TweakManager()

    let dock = DockClickTweak()
    let switcher = AppSwitcherTweak()
    let maximize = MaximizeTweak()
    let windowSwitcher = WindowSwitcherTweak()
    var tweaks: [Tweak] { [dock, switcher, maximize, windowSwitcher] }

    private let settings = SettingsStore.shared
    private let permissions = PermissionMonitor.shared
    private var wakeToken: NSObjectProtocol?

    func start() {
        settings.onChange = { [weak self] in self?.reconcile() }
        permissions.onChange = { [weak self] _ in self?.reconcile() }
        permissions.start()
        // After sleep the window server may have dropped the event tap;
        // restarting tweaks that need it is cheap and makes wake robust.
        wakeToken = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            if self.maximize.isRunning { self.maximize.stop() }
            if self.windowSwitcher.isRunning { self.windowSwitcher.stop() }
            self.reconcile()
        }
        reconcile()
    }

    func stopAll() {
        tweaks.forEach { $0.stop() }
    }

    /// Brings every tweak's running state in line with settings/permissions.
    func reconcile() {
        let trusted = permissions.accessibilityGranted
        for tweak in tweaks {
            tweak.apply(settings)
            let shouldRun = !settings.pauseAll && tweak.isWanted(settings) && (!tweak.requiresAccessibility || trusted)
            if shouldRun && !tweak.isRunning { tweak.start() }
            if !shouldRun && tweak.isRunning { tweak.stop() }
        }
        objectWillChange.send()
    }

    /// Text shown under About → Diagnostics (local only, never sent anywhere).
    func diagnostics() -> String {
        let info = ProcessInfo.processInfo
        var lines = [
            "MacShift \(AppInfo.version) (\(AppInfo.build))",
            "macOS \(info.operatingSystemVersionString)",
            "Architecture: \(AppInfo.architecture)",
            "Accessibility: \(permissions.accessibilityGranted ? "granted" : "not granted")",
            "Screen Recording: \(permissions.screenRecordingGranted ? "granted" : "not granted")",
            "Paused: \(settings.pauseAll)",
        ]
        for tweak in tweaks {
            lines.append("Tweak \(tweak.id): \(tweak.isRunning ? "running" : "stopped")")
        }
        lines.append("Observed apps (minimize history): \(WindowLedger.shared.observedProcessCount)")
        lines.append("Remembered window frames: \(maximize.rememberedWindowCount)")
        lines.append(String(format: "Memory (physical footprint): %.1f MB", AppInfo.physicalFootprintMB))
        return lines.joined(separator: "\n")
    }
}
