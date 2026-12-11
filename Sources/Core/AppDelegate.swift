//
//  AppDelegate.swift
//  Luma
//
//  One process, menu-bar agent (LSUIElement). Opening Luma again from
//  /Applications or Spotlight always brings up Settings — even when the
//  menu bar icon is hidden — so the app can always be configured and quit.
//

import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let showSettingsNotification = Notification.Name("nl.macshift.app.showSettings")

    private let settingsWindow = SettingsWindowController()
    private let menuBar = MenuBarController()
    private var launchedAsLoginItem = false
    private var notchSettingsWatch: AnyCancellable?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if let event = NSAppleEventManager.shared().currentAppleEvent,
           event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem {
            launchedAsLoginItem = true
        }
        // Fallback: whether a ServiceManagement login item carries that flag
        // isn't documented. The Dock starts when the user session starts, so
        // a launch within a minute of it is treated as a login launch.
        if let dockLaunch = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.launchDate,
           Date().timeIntervalSince(dockLaunch) < 60 {
            launchedAsLoginItem = true
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Single instance: hand over to the running copy and quit.
        let me = NSRunningApplication.current
        if let bundleID = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
               .contains(where: { $0.processIdentifier != me.processIdentifier && !$0.isTerminated }) {
            DistributedNotificationCenter.default().postNotificationName(
                Self.showSettingsNotification, object: nil, userInfo: nil, deliverImmediately: true)
            NSApp.terminate(nil)
            return
        }

        NSApp.setActivationPolicy(.accessory)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(showSettingsFromOtherInstance),
            name: Self.showSettingsNotification, object: nil, suspensionBehavior: .deliverImmediately)

        let settings = SettingsStore.shared
        menuBar.openSettings = { [weak self] in self?.settingsWindow.show() }
        TweakManager.shared.start()
        // Settings changes also refresh the menu bar icon.
        let reconcile = settings.onChange
        settings.onChange = { [weak self] in
            reconcile?()
            self?.menuBar.update()
            SelfieController.shared.apply()
            NotchStateManager.shared.apply()
        }
        menuBar.update()
        // Notch settings apply live (sizes, speeds, HUDs), batched per run loop.
        notchSettingsWatch = NotchSettings.shared.objectWillChange
            .debounce(for: .milliseconds(30), scheduler: RunLoop.main)
            .sink { NotchStateManager.shared.apply() }
        SelfieController.shared.apply()   // independent of the tweaks
        NotchStateManager.shared.apply()

        // Luma starts with the user session by default (once; the user can
        // turn it off under General or Notch → Launch at login).
        if !UserDefaults.standard.bool(forKey: "luma.loginItemDefaulted") {
            UserDefaults.standard.set(true, forKey: "luma.loginItemDefaulted")
            if !LoginItem.isEnabled { _ = LoginItem.set(true) }
        }

        let firstLaunch = !settings.hasCompletedFirstLaunch
        settings.hasCompletedFirstLaunch = true
        if firstLaunch || !PermissionMonitor.shared.accessibilityGranted {
            settingsWindow.show(pane: .permissions)
            if firstLaunch, !PermissionMonitor.shared.accessibilityGranted {
                PermissionMonitor.shared.requestAccessibility()
            }
        } else if !launchedAsLoginItem {
            settingsWindow.show()
        }
    }

    /// Reopening the app (Finder, Spotlight, Dock) always shows Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsWindow.show()
        return false
    }

    @objc private func showSettingsFromOtherInstance() {
        settingsWindow.show()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        TweakManager.shared.stopAll()
        SelfieController.shared.close(animated: false)
    }
}
