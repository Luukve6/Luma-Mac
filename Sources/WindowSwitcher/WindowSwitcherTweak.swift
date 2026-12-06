//
//  WindowSwitcherTweak.swift
//  MacShift
//
//  Optional window switcher in the style of Alt+Tab on Windows: hold ⌘ (or
//  ⌥), press Tab, and a grid of live window previews appears; release the
//  modifier to switch to the selected *window*. Off by default.
//
//  How: a session keyboard event tap (public Quartz API, Accessibility
//  permission) sees ⌘⇥ before the Dock's native switcher and swallows it.
//  The tap runs on its own thread and does no work beyond deciding whether
//  to swallow a key; everything else happens on the main thread. While the
//  switcher is closed it only looks at Tab key presses.
//
//  Keys while open: Tab / ⇧Tab / arrows / ` move · Return or Space switch ·
//  Esc cancels · Q quits the app · W closes the window · H hides the app.
//  Clicking a preview switches to it; its red ✕ (on hover) closes it.
//

import AppKit

final class WindowSwitcherTweak: Tweak {
    let id = "windowSwitcher"
    let requiresAccessibility = true
    private(set) var isRunning = false

    private let controller = WindowSwitcherController()
    private var keyboard: SwitcherKeyboardTap?

    func isWanted(_ s: SettingsStore) -> Bool { s.windowSwitcherEnabled }

    func apply(_ s: SettingsStore) {
        controller.showsPreviews = s.windowSwitcherShowPreviews
        controller.includeMinimized = s.windowSwitcherIncludeMinimized
        controller.includeWindowless = s.windowSwitcherIncludeAppsWithoutWindows
        keyboard?.shortcut = s.windowSwitcherShortcut
        controller.shortcut = s.windowSwitcherShortcut
    }

    func start() {
        guard !isRunning else { return }
        let keyboard = SwitcherKeyboardTap(controller: controller)
        keyboard.shortcut = controller.shortcut
        guard keyboard.start() else {
            Log.switcher.error("window switcher: could not create keyboard tap")
            return
        }
        controller.keyboard = keyboard
        self.keyboard = keyboard
        isRunning = true
        Log.switcher.debug("window switcher started")
    }

    func stop() {
        guard isRunning else { return }
        keyboard?.stop()
        keyboard = nil
        controller.keyboard = nil
        controller.cancel()
        isRunning = false
        Log.switcher.debug("window switcher stopped")
    }
}

// MARK: - Keyboard

final class SwitcherKeyboardTap {
    private weak var controller: WindowSwitcherController?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // Shared between the main thread and the tap thread.
    private let lock = NSLock()
    private var _active = false
    private var _shortcut: WindowSwitcherShortcut = .commandTab

    // Tap-thread only.
    private var swallowTabUp = false

    init(controller: WindowSwitcherController) {
        self.controller = controller
    }

    var shortcut: WindowSwitcherShortcut {
        get { lock.withLock { _shortcut } }
        set { lock.withLock { _shortcut = newValue } }
    }

    /// Whether the switcher is open (keys are being consumed).
    var isActive: Bool {
        get { lock.withLock { _active } }
        set { lock.withLock { _active = newValue } }
    }

    func start() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                return Unmanaged<SwitcherKeyboardTap>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self, let source = self.source else { ready.signal(); return }
            self.runLoop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "MacShift.KeyboardTap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop {
            if let source { CFRunLoopRemoveSource(runLoop, source, .commonModes) }
            CFRunLoopStop(runLoop)
        }
        tap = nil
        source = nil
        runLoop = nil
        thread = nil
        isActive = false
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        let (active, shortcut) = lock.withLock { (_active, _shortcut) }
        let modifier = shortcut.modifier

        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            // A release may have been missed while the tap was off.
            if active, !CGEventSource.flagsState(.combinedSessionState).contains(modifier) {
                isActive = false
                DispatchQueue.main.async { [weak controller] in controller?.commit() }
            }
            return pass

        case .flagsChanged:
            if active, !event.flags.contains(modifier) {
                isActive = false
                DispatchQueue.main.async { [weak controller] in controller?.commit() }
            }
            return pass

        case .keyDown:
            let code = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let shift = flags.contains(.maskShift)
            if !active {
                guard code == WindowSwitcherPlanner.tabKey, flags.contains(modifier),
                      !flags.contains(.maskControl),
                      shortcut == .commandTab || !flags.contains(.maskCommand) else { return pass }
                isActive = true
                swallowTabUp = true
                DispatchQueue.main.async { [weak controller] in controller?.begin(backward: shift) }
                return nil
            }
            var command = WindowSwitcherPlanner.command(forKeyCode: code, shift: shift)
            // Q/W/M/H act only together with the switcher's modifier, so
            // stray typing can never quit, close or minimize anything.
            if command.isDestructive, !flags.contains(modifier) { command = .swallow }
            if command == .commit || command == .cancel { isActive = false }
            if code == WindowSwitcherPlanner.tabKey { swallowTabUp = true }
            DispatchQueue.main.async { [weak controller] in controller?.handle(command) }
            return nil

        case .keyUp:
            if active { return nil }
            if swallowTabUp, event.getIntegerValueField(.keyboardEventKeycode) == WindowSwitcherPlanner.tabKey {
                swallowTabUp = false
                return nil
            }
            return pass

        default:
            return pass
        }
    }
}

// MARK: - Controller (main thread)

final class WindowSwitcherController {
    weak var keyboard: SwitcherKeyboardTap?
    var showsPreviews = true
    var includeMinimized = true
    var includeWindowless = true
    var shortcut: WindowSwitcherShortcut = .commandTab

    /// A quick tap switches without the panel ever appearing.
    private static let showDelay: TimeInterval = 0.12

    private lazy var panel = SwitcherPanel()
    private var model: SwitcherModel { panel.model }
    private let thumbnails = ThumbnailProvider()
    private let catalogQueue = DispatchQueue(label: "MacShift.WindowCatalog", qos: .userInitiated)

    private var isOpen = false
    private var generation = 0
    private var showWork: DispatchWorkItem?
    private var openedBackward = false
    private var hoverArmedAt: CGPoint?
    private var mouseMonitor: Any?
    private var screen: NSScreen?

    // MARK: Lifecycle

    func begin(backward: Bool) {
        if isOpen { handle(backward ? .previous : .next); return }
        isOpen = true
        generation += 1
        let current = generation
        openedBackward = backward

        let apps = WindowCatalog.regularApps()
        let onScreen = WindowCatalog.onScreenWindows(apps: apps)
        let frontPid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let previews = showsPreviews && ThumbnailProvider.hasPermission
        model.metrics = SwitcherMetrics(previews: previews, scale: 1)
        model.thumbnails = [:]
        model.items = onScreen
        model.selection = WindowSwitcherPlanner.initialIndex(
            count: onScreen.count, firstIsFrontmost: onScreen.first?.pid == frontPid, backward: backward)
        model.onPick = { [weak self] index in self?.pick(index) }
        model.onHover = { [weak self] index in self?.hover(index) }
        model.onAction = { [weak self] index, command in self?.perform(command, at: index) }
        model.hovered = nil

        // Previews start immediately so they're ready when the panel shows.
        if previews {
            let scale = (NSScreen.screens.map(\.backingScaleFactor).max() ?? 2)
            thumbnails.maxPointSize = model.metrics.thumbSize   // full size; may be drawn smaller
            thumbnails.capture(windowIDs: onScreen.compactMap(\.windowID), scale: scale) { [weak self] id, image in
                guard let self, self.isOpen, self.generation == current else { return }
                self.model.thumbnails[id] = image
            }
        }

        // Accessibility pairing, minimized/hidden windows, windowless apps.
        let (includeMinimized, includeWindowless) = (self.includeMinimized, self.includeWindowless)
        catalogQueue.async { [weak self] in
            let full = WindowCatalog.enrich(onScreen, apps: apps, includeMinimized: includeMinimized,
                                            includeWindowless: includeWindowless)
            DispatchQueue.main.async {
                guard let self, self.isOpen, self.generation == current else { return }
                self.replaceItems(full, frontPid: frontPid)
            }
        }

        let work = DispatchWorkItem { [weak self] in self?.show() }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.showDelay, execute: work)
    }

    func handle(_ command: SwitcherCommand) {
        guard isOpen else { return }
        switch command {
        case .commit: commit()
        case .cancel: cancel()
        case .swallow: break
        case .quitApp, .closeWindow, .hideApp: perform(command, at: model.selection)
        default:
            model.selection = WindowSwitcherPlanner.move(model.selection, command, count: model.items.count, columns: model.columns)
            if !panel.isVisible { show() }   // pressing Tab again: show right away
        }
    }

    func commit() {
        guard isOpen else { return }
        let item = model.selectedItem
        close()
        guard let item else { return }
        WindowLedger.shared.noteDockInteraction(pid: item.pid, kind: .windowSwitcher)
        if item.pid == getpid() { WindowFocuser.focusOwn(item); return }
        DispatchQueue.global(qos: .userInteractive).async {
            WindowFocuser.focus(item)
        }
        Log.switcher.debug("window switcher → \(item.appName, privacy: .public)")
    }

    func cancel() {
        guard isOpen else { return }
        keyboard?.isActive = false
        close()
    }

    private func close() {
        isOpen = false
        generation += 1
        showWork?.cancel()
        showWork = nil
        thumbnails.cancel()
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        panel.orderOut(nil)
        // Release everything the switcher held (images, AX elements).
        model.items = []
        model.thumbnails = [:]
        model.hovered = nil
    }

    private func show() {
        guard isOpen, !panel.isVisible else { return }
        showWork?.cancel()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let screen else { return }
        self.screen = screen
        panel.layout(on: screen)
        hoverArmedAt = mouse
        panel.orderFrontRegardless()
        // A click outside the panel closes it.
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.cancel()
        }
    }

    // MARK: Updates

    private func replaceItems(_ items: [SwitcherItem], frontPid: pid_t?) {
        let previousID = model.selectedItem?.id
        let wasEmpty = model.items.isEmpty
        model.items = items
        if wasEmpty {
            model.selection = WindowSwitcherPlanner.initialIndex(
                count: items.count, firstIsFrontmost: items.first?.pid == frontPid && items.first?.kind == .window,
                backward: openedBackward)
        } else if let previousID, let index = items.firstIndex(where: { $0.id == previousID }) {
            model.selection = index
        } else {
            model.selection = min(model.selection, max(0, items.count - 1))
        }
        if panel.isVisible, let screen { panel.layout(on: screen) }
    }

    private func removeItems(where predicate: (SwitcherItem) -> Bool) {
        let selection = model.selection
        let selectedID = model.selectedItem?.id
        model.hovered = nil
        model.items.removeAll(where: predicate)
        if model.items.isEmpty { cancel(); return }
        // Keep the same window selected when another one is removed.
        model.selection = model.items.firstIndex { $0.id == selectedID } ?? min(selection, model.items.count - 1)
        if panel.isVisible, let screen { panel.layout(on: screen) }
    }

    // MARK: Mouse

    private func hover(_ index: Int) {
        // Ignore the hover that fires because the panel appeared under a
        // resting pointer; follow the mouse once it actually moves.
        let mouse = NSEvent.mouseLocation
        if let armed = hoverArmedAt {
            guard hypot(mouse.x - armed.x, mouse.y - armed.y) > 3 else { return }
            hoverArmedAt = nil
        }
        if model.items.indices.contains(index), model.selection != index { model.selection = index }
    }

    private func pick(_ index: Int) {
        guard model.items.indices.contains(index) else { return }
        model.selection = index
        keyboard?.isActive = false
        commit()
    }

    // MARK: Actions on the selected item

    private func perform(_ command: SwitcherCommand, at index: Int) {
        guard isOpen, model.items.indices.contains(index) else { return }
        let item = model.items[index]
        switch command {
        case .quitApp:
            guard let app = NSRunningApplication(processIdentifier: item.pid), item.pid != getpid() else { return }
            app.terminate()
            removeItems { $0.pid == item.pid }

        case .closeWindow:
            guard !item.isWindowless else { return }
            if item.pid == getpid() {
                NSApp.windows.first { item.windowID.map(Int.init) == $0.windowNumber }?.performClose(nil)
            } else {
                DispatchQueue.global(qos: .userInitiated).async { _ = WindowFocuser.close(item) }
            }
            removeItems { $0.id == item.id }

        case .hideApp:
            guard let app = NSRunningApplication(processIdentifier: item.pid), item.pid != getpid() else { return }
            app.hide()
            for i in model.items.indices where model.items[i].pid == item.pid && model.items[i].kind == .window {
                model.items[i].kind = .hiddenApp
            }

        default: break
        }
    }
}
