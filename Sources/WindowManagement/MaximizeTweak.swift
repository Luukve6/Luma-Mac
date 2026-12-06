//
//  MaximizeTweak.swift
//  MacShift
//
//  Windows-style maximize for the green window button:
//    • click         → window fills the screen's visible frame (menu bar and
//                      Dock stay, same Space, no fullscreen Space)
//    • click again   → original frame is restored
//    • ⌥-click       → native macOS fullscreen
//
//  Mechanism: an event tap that only listens to left mouse down/up. For each
//  mouse-down a cheap window-list check rejects every click that is not in
//  the top-left corner of a normal window; only the rest are AX hit tested.
//  Only a click that AX positively identifies as the green button of a
//  window whose frame is settable is consumed — everything else (including
//  the hover menu, which needs no click) is passed through untouched.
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

    private var restoreOnSecondClick = true
    private var interceptor: GreenButtonInterceptor?
    private var savedFrames: [WindowKey: CGRect] = [:]
    private var terminationObserver: NSObjectProtocol?
    private let config = InterceptorConfig()

    func isWanted(_ s: SettingsStore) -> Bool { s.maximizeEnabled }

    func apply(_ s: SettingsStore) {
        restoreOnSecondClick = s.maximizeRestoreOnSecondClick
        config.optionForFullscreen = s.maximizeOptionForFullscreen
    }

    func start() {
        guard interceptor == nil else { return }
        let interceptor = GreenButtonInterceptor(config: config) { [weak self] window in
            DispatchQueue.main.async { self?.toggle(window) }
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
        Log.window.debug("stopped")
    }

    // MARK: Maximize / restore

    private func toggle(_ window: AXUIElement) {
        guard let current = AX.frame(window),
              let screen = ScreenGeometry.screen(forAXFrame: current) else { return }
        // visibleFrame excludes the menu bar (and the notch area with it) and
        // the Dock — unless the Dock auto-hides, in which case it is available.
        let target = ScreenGeometry.axRect(fromAppKit: screen.visibleFrame, primaryHeight: ScreenGeometry.primaryHeight)
        let key = WindowKey(window)

        switch MaximizePlanner.decide(current: current, target: target, saved: savedFrames[key],
                                      restoreOnSecondClick: restoreOnSecondClick) {
        case .maximize(let frame):
            savedFrames[key] = current
            if savedFrames.count > 256 { savedFrames.remove(at: savedFrames.startIndex) }
            setFrame(window, frame)
            Log.window.debug("maximized \(String(describing: current), privacy: .public) → \(String(describing: frame), privacy: .public)")
        case .restore(let frame):
            savedFrames[key] = nil
            setFrame(window, frame)
            Log.window.debug("restored → \(String(describing: frame), privacy: .public)")
        case .none:
            break
        }
    }

    private func setFrame(_ window: AXUIElement, _ frame: CGRect) {
        // Position → size → position: moving first lets the size fit on the
        // destination screen; the final move corrects any clamping an app
        // applied while resizing (minimum/maximum sizes are respected by the
        // app itself, which simply refuses sizes outside its limits).
        AX.setPosition(window, frame.origin)
        AX.setSize(window, frame.size)
        AX.setPosition(window, frame.origin)
    }

    var rememberedWindowCount: Int { savedFrames.count }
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

final class GreenButtonInterceptor {
    private let config: InterceptorConfig
    private let onMaximize: (AXUIElement) -> Void

    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    // Tap-thread state.
    private var swallowNextUp = false
    private var stripOptionOnNextUp = false
    private let ownPid = getpid()
    private let systemWide: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, 0.1)
        return element
    }()

    init(config: InterceptorConfig, onMaximize: @escaping (AXUIElement) -> Void) {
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
            if stripOptionOnNextUp {
                stripOptionOnNextUp = false
                event.flags.remove(.maskAlternate)
            }
            return Unmanaged.passUnretained(event)

        case .leftMouseDown:
            swallowNextUp = false
            stripOptionOnNextUp = false
            guard event.getIntegerValueField(.mouseEventClickState) == 1,
                  let hit = greenButton(at: event.location) else {
                return Unmanaged.passUnretained(event)
            }
            let flags = event.flags
            if flags.contains(.maskAlternate) {
                // ⌥-click: hand the native button a plain click → fullscreen.
                // With the option off, ⌥-click keeps macOS's own meaning.
                if config.optionForFullscreen && hit.isFullScreenButton {
                    event.flags.remove(.maskAlternate)
                    stripOptionOnNextUp = true
                }
                return Unmanaged.passUnretained(event)
            }
            if !flags.intersection([.maskCommand, .maskControl, .maskShift]).isEmpty {
                return Unmanaged.passUnretained(event)
            }
            swallowNextUp = true
            onMaximize(hit.window)
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private struct Hit {
        let window: AXUIElement
        let isFullScreenButton: Bool
    }

    /// Positively identifies the green button of a resizable, non-fullscreen
    /// standard window under `point` (Quartz coordinates), or returns nil.
    private func greenButton(at point: CGPoint) -> Hit? {
        // 1. Cheap pre-filter on the window server's list: is the topmost
        //    normal (layer 0) window here clicked near its top-left corner?
        guard let pid = Self.ownerOfNormalWindowCorner(at: point), pid != ownPid else { return nil }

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
        return Hit(window: window, isFullScreenButton: isFullScreen)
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
