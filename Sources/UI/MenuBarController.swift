//
//  MenuBarController.swift
//  MacShift
//
//  Optional status item. Hiding it removes only the icon; every tweak keeps
//  running. MacShift can always be reached again by opening the app from
//  /Applications or Spotlight, which shows the Settings window.
//

import AppKit

final class MenuBarController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?
    private let settings = SettingsStore.shared
    var openSettings: () -> Void = {}

    func update() {
        if settings.showMenuBarIcon {
            if item == nil { install() }
            refreshIcon()
        } else if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func install() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.toolTip = "MacShift"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item
    }

    private func refreshIcon() {
        guard let button = item?.button else { return }
        button.image = MenuBarIcon.image(paused: settings.pauseAll)
    }

    // Rebuilt on open so it always reflects current state; nothing runs idle.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let trusted = PermissionMonitor.shared.accessibilityGranted

        let header = NSMenuItem(title: settings.pauseAll ? "MacShift — Paused" : "MacShift — Active", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        if !trusted {
            let warn = NSMenuItem(title: "Accessibility Permission Needed…", action: #selector(grant), keyEquivalent: "")
            warn.target = self
            warn.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(warn)
        }
        menu.addItem(.separator())

        menu.addItem(toggle("Dock Click to Minimize", settings.dockClickToMinimize, #selector(toggleDock)))
        menu.addItem(toggle("Window Switcher (\(settings.windowSwitcherShortcut.symbol))", settings.windowSwitcherEnabled, #selector(toggleWindowSwitcher)))
        if !(settings.windowSwitcherEnabled && settings.windowSwitcherShortcut == .commandTab) {
            menu.addItem(toggle("Restore on ⌘⇥", settings.switcherRestoreEnabled, #selector(toggleSwitcher)))
        }
        menu.addItem(toggle("Windows-Style Maximize", settings.maximizeEnabled, #selector(toggleMaximize)))
        menu.addItem(.separator())
        menu.addItem(toggle("Pause All Tweaks", settings.pauseAll, #selector(togglePause)))
        menu.addItem(.separator())

        let open = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        open.target = self
        menu.addItem(open)
        let quit = NSMenuItem(title: "Quit MacShift", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    private func toggle(_ title: String, _ on: Bool, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = on ? .on : .off
        return item
    }

    @objc private func toggleDock() { settings.dockClickToMinimize.toggle() }
    @objc private func toggleSwitcher() { settings.switcherRestoreEnabled.toggle() }
    @objc private func toggleWindowSwitcher() { settings.windowSwitcherEnabled.toggle() }
    @objc private func toggleMaximize() { settings.maximizeEnabled.toggle() }
    @objc private func togglePause() { settings.pauseAll.toggle(); refreshIcon() }
    @objc private func showSettings() { openSettings() }
    @objc private func grant() { PermissionMonitor.shared.requestAccessibility() }
}
