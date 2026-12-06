//
//  SwitcherRestorePlanner.swift
//  MacShift
//
//  Pure decision logic for "restore a minimized window when an app is
//  activated with ⌘⇥". Free of AppKit/AX for unit testing.
//

import Foundation

struct ActivationContext: Equatable {
    /// Whether ⌘ is still held at the moment of activation.
    var commandHeld: Bool
    /// Seconds since the last modifier-key change (⌘ press/release).
    var secondsSinceFlagsChanged: Double
    /// Seconds since the last left mouse-down anywhere.
    var secondsSinceMouseDown: Double
    /// Seconds since the last key press (any key).
    var secondsSinceKeyDown: Double
    /// Whether MacShift's Dock tweak touched this app very recently.
    var recentDockInteraction: Bool
    var visibleWindowCount: Int
    var minimizedWindowCount: Int
}

enum SwitcherRestorePlanner {
    /// How recently ⌘ must have been released for an activation to count as
    /// coming from the app switcher. The switcher activates on ⌘ release;
    /// measured on macOS 27 the activation notification arrives ~0.8 s later.
    static let keyboardWindow: Double = 1.5

    /// Whether the activation was caused by the ⌘⇥ switcher rather than a
    /// mouse click (Dock, window) or a launch from Spotlight/Finder. Uses the
    /// system's own input timestamps, so no keyboard monitoring is needed.
    static func isSwitcherActivation(_ c: ActivationContext) -> Bool {
        if c.commandHeld { return true }
        // ⌘ released recently, and nothing typed or clicked since — the last
        // key press was ⇥ while ⌘ was down (Spotlight's Return comes after).
        return c.secondsSinceFlagsChanged <= keyboardWindow
            && c.secondsSinceFlagsChanged < c.secondsSinceMouseDown
            && c.secondsSinceFlagsChanged <= c.secondsSinceKeyDown
    }

    static func shouldRestore(_ c: ActivationContext, onlyWhenNoVisibleWindows: Bool) -> Bool {
        // Never fight the Dock tweak: a Dock minimize must stay minimized.
        guard !c.recentDockInteraction else { return false }
        guard c.minimizedWindowCount > 0 else { return false }
        if onlyWhenNoVisibleWindows && c.visibleWindowCount > 0 { return false }
        return isSwitcherActivation(c)
    }
}
