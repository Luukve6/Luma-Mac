//
//  ScreenGeometry.swift
//  MacShift
//
//  Conversions between AppKit (bottom-left origin) and Quartz/AX
//  (top-left origin) global coordinates, plus maximize-frame math.
//  The pure functions here are covered by Tests/main.swift.
//

import AppKit

enum ScreenGeometry {
    /// Height of the primary display (the one whose AppKit origin is 0,0).
    /// Coordinate flips must always use this display, never NSScreen.main.
    static var primaryHeight: CGFloat {
        NSScreen.screens.first(where: { $0.frame.origin == .zero })?.frame.height
            ?? NSScreen.screens.first?.frame.height ?? 0
    }

    /// AppKit rect → AX rect.
    static func axRect(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// AX rect → AppKit rect. The flip is its own inverse.
    static func appKitRect(fromAX rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        axRect(fromAppKit: rect, primaryHeight: primaryHeight)
    }

    /// The screen a window belongs to: the one with the largest overlap,
    /// falling back to the screen containing its centre.
    static func screen(forAXFrame frame: CGRect) -> NSScreen? {
        let appKitFrame = appKitRect(fromAX: frame, primaryHeight: primaryHeight)
        var best: (NSScreen, CGFloat)?
        for screen in NSScreen.screens {
            let overlap = screen.frame.intersection(appKitFrame)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            if area > (best?.1 ?? 0) { best = (screen, area) }
        }
        if let best { return best.0 }
        let center = CGPoint(x: appKitFrame.midX, y: appKitFrame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
    }

    /// Whether two frames are equal within a tolerance. Apps round sizes to
    /// their own increments (Terminal rows, for example), so exact equality
    /// is too strict.
    static func approximatelyEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 24) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.maxX - b.maxX) <= tolerance && abs(a.maxY - b.maxY) <= tolerance
    }

    /// A sensible "restored" frame when no original frame is known (for
    /// example a window that was already maximized before MacShift started).
    static func defaultRestoredFrame(in visible: CGRect) -> CGRect {
        visible.insetBy(dx: visible.width * 0.15, dy: visible.height * 0.12).integral
    }
}
