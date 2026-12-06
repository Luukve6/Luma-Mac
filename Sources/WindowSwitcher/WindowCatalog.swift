//
//  WindowCatalog.swift
//  MacShift
//
//  Lists the windows the switcher shows, most recently used first:
//    1. on-screen windows of regular apps, in window-server z-order (front
//       to back = most recently used) — one fast CGWindowList call;
//    2. then, read through Accessibility on a background queue: minimized
//       windows, windows of hidden apps, and (optionally) running apps
//       without any window.
//  Accessibility windows are paired with window-server windows by owner
//  and frame (both use top-left global coordinates). There is no public
//  API that maps one to the other directly.
//

import AppKit
import ApplicationServices

struct SwitcherItem: Identifiable {
    enum Kind { case window, minimized, hiddenApp, appWithoutWindows }

    let id: Int
    let pid: pid_t
    var kind: Kind
    var windowID: CGWindowID?
    var element: AXUIElement?
    var title: String
    let appName: String
    let icon: NSImage?
    var frame: CGRect

    var isWindowless: Bool { kind == .appWithoutWindows }
    var displayTitle: String { title.isEmpty ? appName : title }
}

enum WindowCatalog {
    private static let minimumSide: CGFloat = 60

    /// Regular (Dock-visible) apps by pid, except MacShift's own agent
    /// process when it has no Settings window open.
    static func regularApps() -> [pid_t: NSRunningApplication] {
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
            apps[app.processIdentifier] = app
        }
        return apps
    }

    /// Step 1 (main thread, ~1 ms): on-screen windows in z-order.
    static func onScreenWindows(apps: [pid_t: NSRunningApplication]) -> [SwitcherItem] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return [] }
        var items: [SwitcherItem] = []
        for info in list {
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let app = apps[pid],
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  ((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.01,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.width >= minimumSide, bounds.height >= minimumSide
            else { continue }
            items.append(SwitcherItem(
                id: Int(number), pid: pid, kind: .window, windowID: number, element: nil,
                title: info[kCGWindowName as String] as? String ?? "",   // only with Screen Recording
                appName: app.localizedName ?? "", icon: app.icon, frame: bounds))
        }
        return items
    }

    /// Step 2 (background queue): pairs on-screen windows with their AX
    /// element (needed to focus/close/minimize them and for titles), drops
    /// window-server windows that aren't real app windows, and appends
    /// minimized windows, hidden apps' windows and windowless apps.
    static func enrich(_ onScreen: [SwitcherItem], apps: [pid_t: NSRunningApplication],
                       includeMinimized: Bool, includeWindowless: Bool) -> [SwitcherItem] {
        var result = onScreen
        var minimized: [SwitcherItem] = []
        var hidden: [SwitcherItem] = []
        var windowless: [SwitcherItem] = []
        var syntheticID = -1

        // Apps in the order they first appear on screen, then the rest.
        var order: [pid_t] = []
        for item in onScreen where !order.contains(item.pid) { order.append(item.pid) }
        for pid in apps.keys.sorted() where !order.contains(pid) { order.append(pid) }

        for pid in order {
            // MacShift's own windows are handled with AppKit on the main
            // thread; AX calls into our own process from here would run
            // AppKit off the main thread.
            guard let app = apps[pid], pid != getpid() else { continue }
            var unmatched = AX.windows(of: pid)
            unmatched.forEach { AXUIElementSetMessagingTimeout($0, AX.defaultTimeout) }
            let onScreenIndexes = result.indices.filter { result[$0].pid == pid }

            // Pair on-screen windows by frame (title breaks ties).
            for index in onScreenIndexes {
                let frame = result[index].frame
                let candidates = unmatched.enumerated().filter { _, window in
                    guard let f = AX.frame(window) else { return false }
                    return ScreenGeometry.approximatelyEqual(f, frame, tolerance: 2)
                }
                let pick = candidates.first { AX.string($0.element, kAXTitleAttribute) == result[index].title && !result[index].title.isEmpty }
                    ?? candidates.first
                guard let pick else { continue }
                result[index].element = pick.element
                if let title = AX.string(pick.element, kAXTitleAttribute), !title.isEmpty { result[index].title = title }
                unmatched.remove(at: pick.offset)
            }

            var appHasWindow = !onScreenIndexes.isEmpty
            for window in unmatched {
                let isMin = AX.isMinimized(window) == true
                guard isMin || AX.isUserWindow(window) else { continue }
                let title = AX.string(window, kAXTitleAttribute) ?? ""
                let item = SwitcherItem(
                    id: syntheticID, pid: pid, kind: isMin ? .minimized : .hiddenApp, windowID: nil, element: window,
                    title: title, appName: app.localizedName ?? "", icon: app.icon, frame: AX.frame(window) ?? .zero)
                syntheticID -= 1
                if isMin {
                    appHasWindow = true
                    if includeMinimized { minimized.append(item) }
                } else if app.isHidden {
                    appHasWindow = true
                    hidden.append(item)
                }
                // A non-minimized window of a visible app that isn't on
                // screen lives on another Space: not listed.
            }
            if !appHasWindow, includeWindowless, pid != getpid() {
                windowless.append(SwitcherItem(
                    id: syntheticID, pid: pid, kind: .appWithoutWindows, windowID: nil, element: nil,
                    title: "", appName: app.localizedName ?? "", icon: app.icon, frame: .zero))
                syntheticID -= 1
            }
        }

        // Window-server windows without an AX counterpart are kept only when
        // the app exposes no AX windows at all (some apps don't), otherwise
        // they're invisible helper windows.
        result = result.filter { item in
            item.element != nil || !result.contains { $0.pid == item.pid && $0.element != nil }
        }
        return result + minimized + hidden + windowless
    }
}

/// Brings a chosen item to the front through public APIs only.
enum WindowFocuser {
    /// MacShift's own window (Settings): AppKit, main thread only.
    static func focusOwn(_ item: SwitcherItem) {
        dispatchPrecondition(condition: .onQueue(.main))
        let window = NSApp.windows.first { item.windowID.map(Int.init) == $0.windowNumber }
        NSApp.activate()
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Another app's window. Safe to call off the main thread.
    static func focus(_ item: SwitcherItem) {
        precondition(item.pid != getpid(), "own windows go through focusOwn")
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }
        if app.isHidden { app.unhide() }
        let window = item.element ?? (item.windowID != nil ? matchElement(for: item) : nil)
        if let window {
            if AX.isMinimized(window) == true { AX.set(window, kAXMinimizedAttribute, kCFBooleanFalse) }
            AX.set(window, kAXMainAttribute, kCFBooleanTrue)
            AX.perform(window, kAXRaiseAction)
        }
        // Make the app frontmost. AX is the reliable way for an agent app;
        // activate() is the documented fallback.
        if !AX.set(AX.app(item.pid), kAXFrontmostAttribute, kCFBooleanTrue) {
            app.activate()
        }
        if let window { AX.set(window, kAXFocusedAttribute, kCFBooleanTrue) }
    }

    /// For the quick ⌘⇥ path, before the background pairing has finished.
    static func matchElement(for item: SwitcherItem) -> AXUIElement? {
        let windows = AX.windows(of: item.pid)
        return windows.first { AX.frame($0).map { ScreenGeometry.approximatelyEqual($0, item.frame, tolerance: 2) } ?? false }
    }

    static func close(_ item: SwitcherItem) -> Bool {
        guard let window = item.element ?? matchElement(for: item),
              let button = AX.element(window, kAXCloseButtonAttribute) else { return false }
        return AX.perform(button, kAXPressAction)
    }

    static func toggleMinimized(_ item: SwitcherItem) -> Bool {
        guard let window = item.element ?? matchElement(for: item) else { return false }
        let minimized = AX.isMinimized(window) == true
        return AX.set(window, kAXMinimizedAttribute, minimized ? kCFBooleanFalse : kCFBooleanTrue)
    }
}
