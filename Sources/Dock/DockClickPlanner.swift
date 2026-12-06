//
//  DockClickPlanner.swift
//  MacShift
//
//  Pure decision logic for a click on a running app's Dock icon. Kept free
//  of AppKit/AX so it can be unit tested (Tests/main.swift).
//

import Foundation

enum DockClickDecision: Equatable {
    /// Leave the click entirely to macOS.
    case none
    /// Restore a minimized window immediately, at mouse-down, so the app
    /// already has a visible window when the Dock's reopen event arrives
    /// (otherwise AppKit would deminiaturize a second, arbitrary window).
    case restoreNow
    /// Minimize (or hide) after mouse-up, once the Dock has finished its own
    /// handling of the click. Acting at mouse-down would let the reopen event
    /// that follows mouse-up bring the window straight back.
    case minimizeAfterMouseUp
}

struct DockClickSnapshot: Equatable {
    var isFrontmost: Bool
    var isHidden: Bool
    var visibleWindowCount: Int
    var minimizedWindowCount: Int
    /// MacShift minimized a window of this app from the Dock and the app has
    /// stayed frontmost since, with that window still minimized.
    var canUndoLastMinimize: Bool = false
}

enum DockClickPlanner {
    static func decide(_ s: DockClickSnapshot, minimizeEnabled: Bool, restoreEnabled: Bool) -> DockClickDecision {
        // A hidden app is un-hidden by the Dock itself; don't interfere.
        if s.isHidden { return .none }
        // Second click after a Dock minimize: bring that window back, even if
        // the app still shows other windows (toggle, like the taskbar).
        if s.canUndoLastMinimize { return restoreEnabled ? .restoreNow : .none }
        if s.visibleWindowCount == 0 {
            return (restoreEnabled && s.minimizedWindowCount > 0) ? .restoreNow : .none
        }
        // Visible windows exist: only the active app is minimized; a
        // background app is simply activated by the Dock as usual.
        return (minimizeEnabled && s.isFrontmost) ? .minimizeAfterMouseUp : .none
    }

    /// A press counts as a click (not a drag or a long-press menu) only when
    /// the pointer barely moved and the button was released quickly.
    static func isPlainClick(distance: CGFloat, duration: TimeInterval) -> Bool {
        distance <= 6 && duration <= 0.6
    }
}
