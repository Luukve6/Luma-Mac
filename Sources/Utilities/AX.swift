//
//  AX.swift
//  MacShift
//
//  Thin, allocation-light wrappers around the public Accessibility API.
//  Every call is synchronous IPC to another process, so callers keep the
//  number of calls small and always set a short messaging timeout.
//

import AppKit
import ApplicationServices

enum AX {
    /// Upper bound for a single AX round trip. A hung target app must never
    /// stall MacShift (or, for the event tap, the user's mouse) for long.
    static let defaultTimeout: Float = 0.25

    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func app(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, defaultTimeout)
        return element
    }

    // MARK: Attribute reads

    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        value(element, attribute) as? String
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> Bool? {
        (value(element, attribute) as? NSNumber)?.boolValue
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let value = value(element, attribute),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    static func elements(_ element: AXUIElement, _ attribute: String) -> [AXUIElement] {
        (value(element, attribute) as? [AXUIElement]) ?? []
    }

    static func url(_ element: AXUIElement, _ attribute: String) -> URL? {
        value(element, attribute) as? URL
    }

    static func point(_ element: AXUIElement, _ attribute: String = kAXPositionAttribute) -> CGPoint? {
        guard let raw = value(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(raw as! AXValue, .cgPoint, &point) ? point : nil
    }

    static func size(_ element: AXUIElement, _ attribute: String = kAXSizeAttribute) -> CGSize? {
        guard let raw = value(element, attribute), CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(raw as! AXValue, .cgSize, &size) ? size : nil
    }

    /// Window frame in AX (top-left origin, primary-display-relative) coordinates.
    static func frame(_ window: AXUIElement) -> CGRect? {
        guard let origin = point(window), let size = size(window) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    static func isSettable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success else { return false }
        return settable.boolValue
    }

    // MARK: Attribute writes

    @discardableResult
    static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    @discardableResult
    static func setPosition(_ element: AXUIElement, _ point: CGPoint) -> Bool {
        var p = point
        guard let value = AXValueCreate(.cgPoint, &p) else { return false }
        return set(element, kAXPositionAttribute, value)
    }

    @discardableResult
    static func setSize(_ element: AXUIElement, _ size: CGSize) -> Bool {
        var s = size
        guard let value = AXValueCreate(.cgSize, &s) else { return false }
        return set(element, kAXSizeAttribute, value)
    }

    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    // MARK: Windows

    static func windows(of pid: pid_t) -> [AXUIElement] {
        elements(app(pid), kAXWindowsAttribute)
    }

    static func isMinimized(_ window: AXUIElement) -> Bool? {
        bool(window, kAXMinimizedAttribute)
    }

    /// Standard, user-facing windows (no panels, sheets, popovers or
    /// invisible helper windows). Apps that expose no subrole are accepted
    /// when the window can be minimized, which is the property we rely on.
    static func isUserWindow(_ window: AXUIElement) -> Bool {
        let subrole = string(window, kAXSubroleAttribute)
        if subrole == kAXStandardWindowSubrole as String { return true }
        if subrole == nil || subrole == kAXUnknownSubrole as String {
            return isSettable(window, kAXMinimizedAttribute)
        }
        return false
    }

    /// The window the user is currently working in: focused first, then main.
    static func activeWindow(of pid: pid_t) -> AXUIElement? {
        let appElement = app(pid)
        return element(appElement, kAXFocusedWindowAttribute) ?? element(appElement, kAXMainWindowAttribute)
    }

    /// Restores a minimized window and gives it focus.
    @discardableResult
    static func restore(_ window: AXUIElement) -> Bool {
        guard set(window, kAXMinimizedAttribute, kCFBooleanFalse) else { return false }
        perform(window, kAXRaiseAction)
        set(window, kAXMainAttribute, kCFBooleanTrue)
        set(window, kAXFocusedAttribute, kCFBooleanTrue)
        return true
    }

    @discardableResult
    static func minimize(_ window: AXUIElement) -> Bool {
        set(window, kAXMinimizedAttribute, kCFBooleanTrue)
    }

    static func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }
}

/// Summary of an application's windows on the current Space, read in a
/// single pass so callers do not repeat AX round trips.
struct WindowCensus {
    var visible: [AXUIElement] = []
    var minimized: [AXUIElement] = []

    init(pid: pid_t) {
        for window in AX.windows(of: pid) {
            switch AX.isMinimized(window) {
            // Anything minimized is by definition a user window. (Observed on
            // macOS 27: minimized windows report subrole AXDialog instead of
            // AXStandardWindow, so the subrole filter must not apply here.)
            case true?: minimized.append(window)
            case false? where AX.isUserWindow(window): visible.append(window)
            default: continue
            }
        }
    }

    var hasVisible: Bool { !visible.isEmpty }
    var hasMinimized: Bool { !minimized.isEmpty }
}
