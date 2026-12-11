//
//  MenuBarIcon.swift
//  Luma
//
//  The Luma logo reduced to a menu bar glyph.
//  Drawn as vectors into an 18×18 pt template image, so it is sharp at every
//  scale and macOS tints it for light/dark menu bars automatically.
//

import AppKit

enum MenuBarIcon {
    static let size = NSSize(width: 18, height: 18)

    static func image(paused: Bool = false) -> NSImage {
        let image = NSImage(size: size, flipped: true) { _ in
            draw(paused: paused)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Luma"
        return image
    }

    /// Drawing in an 18×18, top-left-origin space: the Luma tile as an
    /// outline with the "L" inside (docs/brand/luma-menubar.svg); paused,
    /// the L becomes a short bar.
    static func draw(paused: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setStrokeColor(NSColor.black.cgColor)
        ctx.setLineWidth(1.5)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1.75, y: 1.75, width: 14.5, height: 14.5),
                           cornerWidth: 4.25, cornerHeight: 4.25, transform: nil))
        ctx.strokePath()
        ctx.setLineWidth(2)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        if paused {
            ctx.move(to: CGPoint(x: 6.5, y: 9))
            ctx.addLine(to: CGPoint(x: 11.5, y: 9))
        } else {
            ctx.move(to: CGPoint(x: 6.6, y: 5.4))
            ctx.addLine(to: CGPoint(x: 6.6, y: 11.6))
            ctx.addLine(to: CGPoint(x: 11.6, y: 11.6))
        }
        ctx.strokePath()
    }
}
