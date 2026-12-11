//
//  NotchLayout.swift
//  MacShift
//
//  Pure geometry of Notch Mirror (unit tested): the island's collapsed size
//  (exactly the physical notch), its expanded size around the camera view,
//  its corner radii, and the panel frame it is drawn in. AppKit coordinates
//  (origin bottom-left), points.
//

import CoreGraphics

struct NotchLayout: Equatable {
    /// The physical notch (or, without one, a virtual notch under the menu
    /// bar's top edge), in global AppKit coordinates.
    let notch: CGRect
    let hasPhysicalNotch: Bool
    /// Top edge of the screen the notch is on.
    let screenTop: CGFloat
    /// 1.0 = 320 × 240 pt camera view.
    let scale: CGFloat

    static let baseCamera = CGSize(width: 320, height: 240)
    /// Black border around the camera view.
    static let padding: CGFloat = 8
    /// Space between the notch band and the camera view.
    static let gap: CGFloat = 2
    /// Concave fillets where the island meets the screen's top edge.
    static let earCollapsed: CGFloat = 4
    static let earExpanded: CGFloat = 12
    /// Room around the island for spring overshoot.
    static let margin: CGFloat = 28

    var cameraSize: CGSize {
        CGSize(width: (Self.baseCamera.width * scale).rounded(), height: (Self.baseCamera.height * scale).rounded())
    }
    var cameraCornerRadius: CGFloat { (18 * scale).rounded() }

    var collapsedSize: CGSize { notch.size }
    /// Physical notch corners are ~8–10 pt; never more than a third of its height.
    var collapsedBottomRadius: CGFloat { min(10, notch.height / 3) }

    /// The island when fully open: the notch band on top, the camera below.
    var expandedSize: CGSize {
        let camera = cameraSize
        return CGSize(width: max(camera.width + 2 * Self.padding, notch.width + 2 * Self.earExpanded),
                      height: notch.height + Self.gap + camera.height + Self.padding)
    }
    /// Concentric with the camera view's corners.
    var expandedBottomRadius: CGFloat { cameraCornerRadius + Self.padding }

    /// The island grows first in width, then in height (Dynamic Island style).
    var wideSize: CGSize { CGSize(width: expandedSize.width, height: notch.height) }

    /// Borderless panel the island is drawn in: centered on the notch, its
    /// top flush with the screen's top edge.
    var panelFrame: CGRect {
        let size = expandedSize
        let width = (size.width + 2 * Self.earExpanded + 2 * Self.margin).rounded()
        let height = (size.height + Self.margin).rounded()
        return CGRect(x: (notch.midX - width / 2).rounded(), y: screenTop - height, width: width, height: height)
    }

    /// Fallback for screens without a notch: a notch-sized pill centered
    /// under the top edge, as tall as the menu bar.
    static func virtualNotch(screenFrame: CGRect, menuBarHeight: CGFloat) -> CGRect {
        let height = menuBarHeight > 0 ? menuBarHeight : 32
        let width: CGFloat = 190
        return CGRect(x: (screenFrame.midX - width / 2).rounded(), y: screenFrame.maxY - height, width: width, height: height)
    }

    /// The notch from the screen's areas left and right of the camera
    /// housing (NSScreen.auxiliaryTopLeft/RightArea). Those may be given
    /// relative to the screen's origin; both forms are accepted.
    static func physicalNotch(screenFrame: CGRect, leftArea: CGRect, rightArea: CGRect, safeTop: CGFloat) -> CGRect? {
        guard safeTop > 0 else { return nil }
        var left = leftArea, right = rightArea
        if !screenFrame.insetBy(dx: -1, dy: -1).contains(CGPoint(x: left.midX, y: left.midY)) {
            left = left.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
            right = right.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY)
        }
        let width = right.minX - left.maxX
        guard width > 20 else { return nil }
        return CGRect(x: left.maxX, y: screenFrame.maxY - safeTop, width: width, height: safeTop)
    }
}
