//
//  MaximizePlanner.swift
//  MacShift
//
//  Pure logic for the green button: decide whether a click maximizes,
//  restores, or goes native fullscreen, and which frame to apply. Unit tested.
//

import CoreGraphics

enum MaximizeAction: Equatable {
    case maximize(to: CGRect)
    case restore(to: CGRect)
    case fullscreen   // native macOS fullscreen (own Space, no menu bar/Dock)
    case none
}

/// What a click on the green button of an already maximized window does.
enum MaximizeSecondClick: String, CaseIterable, Identifiable {
    case fullscreen   // maximized → native fullscreen
    case restore      // maximized → original frame
    case nothing

    var id: String { rawValue }
}

enum MaximizePlanner {
    /// - Parameters:
    ///   - current: the window frame now (AX coordinates).
    ///   - target: the screen's visible frame (AX coordinates).
    ///   - saved: the frame MacShift remembered before maximizing, if any.
    ///   - secondClick: what a click on an already maximized window does.
    ///   - option: ⌥ held. On a normal window it goes fullscreen right away;
    ///     on a maximized window it does the other of fullscreen/restore, so
    ///     the original size can always be brought back.
    static func decide(current: CGRect, target: CGRect, saved: CGRect?,
                       secondClick: MaximizeSecondClick, option: Bool = false) -> MaximizeAction {
        let isMaximized = ScreenGeometry.approximatelyEqual(current, target)
        guard isMaximized else { return option ? .fullscreen : .maximize(to: target) }
        let restore: MaximizeAction
        if let saved, !ScreenGeometry.approximatelyEqual(saved, target) {
            restore = .restore(to: saved)
        } else {
            restore = .restore(to: ScreenGeometry.defaultRestoredFrame(in: target))
        }
        switch secondClick {
        case .fullscreen: return option ? restore : .fullscreen
        case .restore: return option ? .fullscreen : restore
        case .nothing: return option ? .fullscreen : .none
        }
    }

    /// Whether `point` is in the region where a window's traffic-light
    /// buttons can be (top-left corner). Used to skip AX hit testing for
    /// virtually every click. Generous enough for tall unified toolbars.
    static func isInTrafficLightRegion(_ point: CGPoint, windowFrame: CGRect) -> Bool {
        let dx = point.x - windowFrame.minX
        let dy = point.y - windowFrame.minY
        return dx >= 0 && dx <= 110 && dy >= 0 && dy <= 64
    }
}
