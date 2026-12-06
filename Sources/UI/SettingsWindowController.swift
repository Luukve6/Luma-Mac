//
//  SettingsWindowController.swift
//  MacShift
//
//  Hosts the SwiftUI settings in an AppKit window. While the window is
//  open MacShift temporarily becomes a regular app (Dock icon, ⌘⇥ entry) so
//  the window can't get lost; on close it returns to a menu-bar-only agent.
//  The SwiftUI hierarchy is released on close to keep idle memory low.
//

import AppKit
import SwiftUI

final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let navigation = SettingsNavigation()

    func show(pane: SettingsPane? = nil) {
        if let pane { navigation.pane = pane }
        if window == nil {
            let hosting = NSHostingController(rootView: SettingsView(navigation: navigation))
            let window = NSWindow(contentViewController: hosting)
            window.title = "MacShift"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.setContentSize(NSSize(width: 700, height: 480))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("MacShiftSettings")
            self.window = window
        }
        PermissionMonitor.shared.refresh()
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        window = nil
        NSApp.setActivationPolicy(.accessory)
    }
}
