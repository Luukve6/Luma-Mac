//
//  MaximizePlanner.swift
//  MacShift
//
//  Pure logic for the green-button toggle: decide whether a click should
//  maximize or restore, and which frame to apply. Unit tested.
//

import CoreGraphics

enum MaximizeAction: Equatable {
    case maximize(to: CGRect)
    case restore(to: CGRect)
    case none
}

enum MaximizePlanner {
    /// - Parameters:
    ///   - current: the window frame now (AX coordinates).
    ///   - target: the screen's visible frame (AX coordinates).
    ///   - saved: the frame MacShift remembered before maximizing, if any.
    static func decide(current: CGRect, target: CGRect, saved: CGRect?, restoreOnSecondClick: Bool) -> MaximizeAction {
        let isMaximized = ScreenGeometry.approximatelyEqual(current, target)
        guard isMaximized else { return .maximize(to: target) }
        guard restoreOnSecondClick else { return .none }
        if let saved, !ScreenGeometry.approximatelyEqual(saved, target) {
            return .restore(to: saved)
        }
        return .restore(to: ScreenGeometry.defaultRestoredFrame(in: target))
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
