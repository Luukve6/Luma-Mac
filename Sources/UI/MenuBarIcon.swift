//
//  MenuBarIcon.swift
//  MacShift
//
//  The MacShift logo reduced to a menu bar glyph: the back window as an
//  outline, the front window solid with the "shift" arrow cut out of it.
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
        image.accessibilityDescription = "MacShift"
        return image
    }

    /// Drawing in an 18×18, top-left-origin space.
    static func draw(paused: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)

        // Back window: outline, upper left.
        let back = CGRect(x: 1.75, y: 2.75, width: 10.5, height: 8.5)
        ctx.setLineWidth(1.5)
        ctx.addPath(CGPath(roundedRect: back, cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.strokePath()

        // Front window: solid, lower right, separated from the outline by a
        // clear gap so the two shapes stay distinct at 16 px.
        let front = CGRect(x: 6, y: 6.5, width: 11, height: 9.5)
        let frontPath = CGPath(roundedRect: front, cornerWidth: 2.25, cornerHeight: 2.25, transform: nil)
        ctx.setBlendMode(.clear)
        ctx.setLineWidth(2.5)
        ctx.addPath(frontPath)
        ctx.strokePath()
        ctx.setBlendMode(.normal)
        ctx.addPath(frontPath)
        ctx.fillPath()

        // Arrow cut out of the front window (or a pause bar when paused).
        ctx.setBlendMode(.clear)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(1.6)
        if paused {
            ctx.move(to: CGPoint(x: 9.5, y: 11.25))
            ctx.addLine(to: CGPoint(x: 13.5, y: 11.25))
        } else {
            let tail = CGPoint(x: 9, y: 13.25)
            let tip = CGPoint(x: 14, y: 8.75)
            ctx.move(to: tail)
            ctx.addLine(to: tip)
            ctx.move(to: CGPoint(x: tip.x - 3.25, y: tip.y))
            ctx.addLine(to: tip)
            ctx.addLine(to: CGPoint(x: tip.x, y: tip.y + 3.25))
        }
        ctx.strokePath()
        ctx.setBlendMode(.normal)
    }
}
