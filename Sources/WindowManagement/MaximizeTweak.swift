//
//  MaximizeTweak.swift
//  MacShift
//
//  Windows-style maximize for the green window button:
//    • click         → window fills the screen's visible frame (menu bar and
//                      Dock stay, same Space, no fullscreen Space)
//    • click again   → native macOS fullscreen (or restore, per setting)
//    • ⌥-click       → normal window: fullscreen; maximized window: the
//                      other of fullscreen/restore (original size)
//
//  Mechanism: an event tap that only listens to left mouse down/up. For each
//  mouse-down a cheap window-list check rejects every click that is not in
//  the top-left corner of a normal window; only the rest are AX hit tested.
//  Only a click that AX positively identifies as the green button of a
//  window whose frame is settable is consumed — everything else (including
//  the hover menu, which needs no click) is passed through untouched.
//  MacShift's own windows are handled in-process with NSWindow's native
//  animated setFrame (an app can't send Accessibility requests to itself
//  from its main thread).
//  The tap runs on its own thread so it can never be delayed by MacShift's
//  UI, and it is removed immediately when the tweak stops or Accessibility
//  permission is revoked.
//

import AppKit
import ApplicationServices

final class MaximizeTweak: Tweak {
    let id = "windows.maximize"
    let requiresAccessibility = true
    var isRunning: Bool { interceptor != nil }

    private var secondClick: MaximizeSecondClick = .fullscreen
    private var animate = true
    private let animator = WindowAnimator()
    private var interceptor: GreenButtonInterceptor?
    private var savedFrames: [WindowKey: CGRect] = [:]
    private var savedOwnFrames: [Int: CGRect] = [:]
    private var terminationObserver: NSObjectProtocol?
    private let config = InterceptorConfig()

    func isWanted(_ s: SettingsStore) -> Bool { s.maximizeEnabled }

    func apply(_ s: SettingsStore) {
        secondClick = s.maximizeSecondClick
        animate = s.maximizeAnimate
        config.optionForFullscreen = s.maximizeOptionForFullscreen
    }

    func start() {
        guard interceptor == nil else { return }
        let interceptor = GreenButtonInterceptor(config: config) { [weak self] target, option in
            DispatchQueue.main.async {
                switch target {
                case .external(let window): self?.toggle(window, option: option)
                case .own(let windowNumber): self?.toggleOwn(windowNumber, option: option)
                }
            }
        }
        guard interceptor.start() else {
            Log.window.error("event tap could not be created")
            return
        }
        self.interceptor = interceptor
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            self?.savedFrames = self?.savedFrames.filter { $0.key.pid != pid } ?? [:]
        }
        Log.window.debug("started")
    }

    func stop() {
        interceptor?.stop()
        interceptor = nil
        if let terminationObserver { NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver) }
        terminationObserver = nil
        savedFrames.removeAll()
        savedOwnFrames.removeAll()
        Log.window.debug("stopped")
    }

    // MARK: Maximize / restore

    private func toggle(_ window: AXUIElement, option: Bool) {
        guard let current = AX.frame(window),
              let screen = ScreenGeometry.screen(forAXFrame: current) else { return }
        // visibleFrame excludes the menu bar (and the notch area with it) and
        // the Dock — unless the Dock auto-hides, in which case it is available.
        let target = ScreenGeometry.axRect(fromAppKit: screen.visibleFrame, primaryHeight: ScreenGeometry.primaryHeight)
        let key = WindowKey(window)

        switch MaximizePlanner.decide(current: current, target: target, saved: savedFrames[key],
                                      secondClick: secondClick, option: option) {
        case .maximize(let frame):
            savedFrames[key] = current
            if savedFrames.count > 256 { savedFrames.remove(at: savedFrames.startIndex) }
            animator.move(window, from: current, to: frame, animated: animate, on: screen)
            Log.window.debug("maximized \(String(describing: current), privacy: .public) → \(String(describing: frame), privacy: .public)")
        case .restore(let frame):
            savedFrames[key] = nil
            animator.move(window, from: current, to: frame, animated: animate, on: screen)
            Log.window.debug("restored → \(String(describing: frame), privacy: .public)")
        case .fullscreen:
            // The remembered original frame is kept: after leaving full
            // screen the window is maximized again, and ⌥-click restores it.
            let ok = AX.set(window, "AXFullScreen", kCFBooleanTrue)
            Log.window.debug("fullscreen ok=\(ok)")
        case .none:
            break
        }
    }

    /// Same toggle for MacShift's own windows, using AppKit directly (AppKit
    /// coordinates throughout; the planner is coordinate-system agnostic).
    private func toggleOwn(_ windowNumber: Int, option: Bool) {
        guard let window = NSApp.windows.first(where: { $0.windowNumber == windowNumber }),
              let screen = window.screen ?? NSScreen.main else { return }
        let animated = animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        switch MaximizePlanner.decide(current: window.frame, target: screen.visibleFrame,
                                      saved: savedOwnFrames[windowNumber], secondClick: secondClick, option: option) {
        case .maximize(let frame):
            savedOwnFrames[windowNumber] = window.frame
            window.setFrame(frame, display: true, animate: animated)
        case .restore(let frame):
            savedOwnFrames[windowNumber] = nil
            window.setFrame(frame, display: true, animate: animated)
        case .fullscreen:
            if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        case .none:
            break
        }
    }

    var rememberedWindowCount: Int { savedFrames.count + savedOwnFrames.count }
}

/// Hashable identity for an AXUIElement (CFEqual/CFHash semantics).
struct WindowKey: Hashable {
    let element: AXUIElement
    let pid: pid_t

    init(_ element: AXUIElement) {
        self.element = element
        self.pid = AX.pid(of: element) ?? 0
    }

    static func == (a: WindowKey, b: WindowKey) -> Bool { CFEqual(a.element, b.element) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}

/// Settings read from the tap thread.
final class InterceptorConfig {
    private let lock = NSLock()
    private var _optionForFullscreen = true
    var optionForFullscreen: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _optionForFullscreen }
        set { lock.lock(); _optionForFullscreen = newValue; lock.unlock() }
    }
}

// MARK: - Event tap

enum MaximizeTarget {
    case external(AXUIElement)
    case own(windowNumber: Int)
}

final class GreenButtonInterceptor {
    private let config: InterceptorConfig
    private let onMaximize: (MaximizeTarget, _ option: Bool) -> Void

    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // Tap-thread state.
    private var swallowNextUp = false
    private let ownPid = getpid()
    private let systemWide: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, 0.1)
        return element
    }()

    init(config: InterceptorConfig, onMaximize: @escaping (MaximizeTarget, _ option: Bool) -> Void) {
        self.config = config
        self.onMaximize = onMaximize
    }

    func start() -> Bool {
        let mask = (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<GreenButtonInterceptor>.fromOpaque(refcon).takeUnretainedValue()
                return me.handle(type, event)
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
        thread.name = "MacShift.EventTap"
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
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)

        case .leftMouseUp:
            if swallowNextUp {
                swallowNextUp = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDown:
            swallowNextUp = false
            guard event.getIntegerValueField(.mouseEventClickState) == 1,
                  let hit = greenButton(at: event.location) else {
                return Unmanaged.passUnretained(event)
            }
            let flags = event.flags
            if flags.contains(.maskAlternate) {
                // ⌥-click: fullscreen, or for a maximized window the original
                // size (decided on the main thread). With the option off,
                // ⌥-click keeps macOS's own meaning.
                guard config.optionForFullscreen && hit.isFullScreenButton else {
                    return Unmanaged.passUnretained(event)
                }
                swallowNextUp = true
                onMaximize(hit.target, true)
                return nil
            }
            if !flags.intersection([.maskCommand, .maskControl, .maskShift]).isEmpty {
                return Unmanaged.passUnretained(event)
            }
            swallowNextUp = true
            onMaximize(hit.target, false)
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private struct Hit {
        let target: MaximizeTarget
        let isFullScreenButton: Bool
    }

    /// Positively identifies the green button of a resizable, non-fullscreen
    /// standard window under `point` (Quartz coordinates), or returns nil.
    private func greenButton(at point: CGPoint) -> Hit? {
        // 1. Cheap pre-filter on the window server's list: is the topmost
        //    normal (layer 0) window here clicked near its top-left corner?
        guard let pid = Self.ownerOfNormalWindowCorner(at: point) else { return nil }
        if pid == ownPid { return ownGreenButton(at: point) }

        // 2. Ask Accessibility what is really under the pointer. The
        //    system-wide hit test respects everything drawn on top (menus,
        //    notifications, Dock tiles, popovers), so a click on any of those
        //    never resolves to a window button.
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &hit) == .success,
              let button = hit else { Log.window.debug("tap: AX hit test failed"); return nil }
        AXUIElementSetMessagingTimeout(button, 0.1)
        guard AX.pid(of: button) == pid else {
            Log.window.debug("tap: element under pointer belongs to another process")
            return nil
        }

        let subrole = AX.string(button, kAXSubroleAttribute)
        let isFullScreen = subrole == kAXFullScreenButtonSubrole as String
        guard isFullScreen || subrole == kAXZoomButtonSubrole as String else {
            Log.window.debug("tap: corner click on \(AX.string(button, kAXRoleAttribute) ?? "?", privacy: .public)/\(subrole ?? "-", privacy: .public)")
            return nil
        }
        guard let window = AX.element(button, kAXWindowAttribute) ?? AX.element(button, kAXParentAttribute) else { return nil }
        AXUIElementSetMessagingTimeout(window, 0.1)

        // 3. Only windows we can actually move and resize; fullscreen windows
        //    keep the native "exit fullscreen" behaviour.
        guard AX.string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole as String,
              AX.bool(window, "AXFullScreen") != true,
              AX.isSettable(window, kAXSizeAttribute),
              AX.isSettable(window, kAXPositionAttribute) else {
            Log.window.debug("tap: green button on unsupported window")
            return nil
        }
        return Hit(target: .external(window), isFullScreenButton: isFullScreen)
    }

    /// MacShift's own windows: ask AppKit on the main thread (the main thread
    /// never waits for this thread, so this cannot deadlock).
    private func ownGreenButton(at quartzPoint: CGPoint) -> Hit? {
        DispatchQueue.main.sync {
            let point = CGPoint(x: quartzPoint.x, y: ScreenGeometry.primaryHeight - quartzPoint.y)
            for window in NSApp.orderedWindows where window.isVisible && window.styleMask.contains(.resizable) {
                guard let button = window.standardWindowButton(.zoomButton), !button.isHidden,
                      let superview = button.superview else { continue }
                let inWindow = superview.convert(button.frame, to: nil)
                guard window.convertToScreen(inWindow).contains(point) else { continue }
                if window.styleMask.contains(.fullScreen) { return nil }
                let canFullScreen = window.collectionBehavior.contains(.fullScreenPrimary)
                    || !window.collectionBehavior.contains(.fullScreenNone)
                return Hit(target: .own(windowNumber: window.windowNumber), isFullScreenButton: canFullScreen)
            }
            return nil
        }
    }

    /// Owner of the frontmost layer-0 window containing `point`, if the point
    /// is in that window's traffic-light corner. Windows on other layers are
    /// skipped: the Dock, screenshot and notch utilities keep transparent
    /// full-screen windows above everything. What is really on top is decided
    /// afterwards by the AX hit test.
    private static func ownerOfNormalWindowCorner(at point: CGPoint) -> pid_t? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return nil }
        for info in list {   // front to back
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict),
                  bounds.contains(point) else { continue }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            let alpha = info[kCGWindowAlpha as String] as? Double ?? 1
            guard layer == 0, alpha > 0 else { continue }
            guard MaximizePlanner.isInTrafficLightRegion(point, windowFrame: bounds) else { return nil }
            return (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value
        }
        return nil
    }
}
