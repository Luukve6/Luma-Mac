//
//  make_icon.swift
//  Luma
//
//  Draws the Luma app icon (the logo without its word mark) as vectors:
//  a black macOS squircle with a softly lit "L". Usage:
//
//      swift Scripts/make_icon.swift out.png [size]
//
//  The geometry matches docs/brand/luma-icon.svg.
//

import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let px = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 1024
let s = CGFloat(px) / 1024

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
// Top-left origin, 1024-unit canvas.
ctx.translateBy(x: 0, y: CGFloat(px))
ctx.scaleBy(x: s, y: -s)

/// macOS icon grid: 824 pt squircle centred on 1024, continuous corners.
func squircle(_ r: CGRect, radius: CGFloat) -> CGPath {
    NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).cgPath
}

let tile = CGRect(x: 100, y: 100, width: 824, height: 824)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(squircle(tile, radius: 186))
ctx.setFillColor(NSColor.black.cgColor)
ctx.fillPath()
ctx.restoreGState()

// Tile: near-black with a faint lift at the top.
ctx.saveGState()
ctx.addPath(squircle(tile, radius: 186))
ctx.clip()
let tileGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(white: 0.11, alpha: 1).cgColor, NSColor(white: 0.035, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(tileGradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
// Hairline highlight along the top edge.
ctx.addPath(squircle(tile.insetBy(dx: 1.5, dy: 1.5), radius: 185))
ctx.setStrokeColor(NSColor(white: 1, alpha: 0.08).cgColor)
ctx.setLineWidth(3)
ctx.strokePath()
ctx.restoreGState()

// The "L": a thick stroke with round ends and a rounded inner corner.
func lPath() -> CGPath {
    let p = CGMutablePath()
    let w: CGFloat = 112          // stroke thickness
    let x0: CGFloat = 318, y0: CGFloat = 288   // top of the stem (left edge, top)
    let bottom: CGFloat = 736, right: CGFloat = 722
    let r = w / 2
    // Stem with a round top, foot with a round end, soft outer corner.
    p.move(to: CGPoint(x: x0, y: y0 + r))
    p.addArc(center: CGPoint(x: x0 + r, y: y0 + r), radius: r, startAngle: .pi, endAngle: 0, clockwise: false)
    p.addLine(to: CGPoint(x: x0 + w, y: bottom - w - 18))
    p.addQuadCurve(to: CGPoint(x: x0 + w + 18, y: bottom - w), control: CGPoint(x: x0 + w, y: bottom - w))
    p.addLine(to: CGPoint(x: right - r, y: bottom - w))
    p.addArc(center: CGPoint(x: right - r, y: bottom - r), radius: r, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
    p.addLine(to: CGPoint(x: x0 + 40, y: bottom))
    p.addQuadCurve(to: CGPoint(x: x0, y: bottom - 40), control: CGPoint(x: x0, y: bottom))
    p.closeSubpath()
    return p
}
let L = lPath()

// Outer glow: light spilling onto the tile.
ctx.saveGState()
ctx.addPath(squircle(tile, radius: 186))
ctx.clip()
ctx.setShadow(offset: .zero, blur: 46, color: NSColor(calibratedRed: 0.82, green: 0.86, blue: 1, alpha: 0.55).cgColor)
ctx.addPath(L)
ctx.setFillColor(NSColor(white: 0.07, alpha: 1).cgColor)
ctx.fillPath()
ctx.restoreGState()

// Body: dark centre, light gathering towards the edges (inner glow).
ctx.saveGState()
ctx.addPath(L)
ctx.clip()
let body = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    NSColor(calibratedRed: 0.36, green: 0.37, blue: 0.43, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.1, alpha: 1).cgColor] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(body, start: CGPoint(x: 330, y: 300), end: CGPoint(x: 700, y: 600), options: [.drawsAfterEndLocation])
for (width, blur, alpha) in [(10.0, 34.0, 0.85), (4.0, 10.0, 0.95)] as [(CGFloat, CGFloat, CGFloat)] {
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: blur, color: NSColor(calibratedRed: 0.93, green: 0.95, blue: 1, alpha: alpha).cgColor)
    ctx.addPath(L)
    ctx.setStrokeColor(NSColor(calibratedRed: 0.95, green: 0.96, blue: 1, alpha: alpha).cgColor)
    ctx.setLineWidth(width)
    ctx.strokePath()
    ctx.restoreGState()
}
ctx.restoreGState()

// Crisp rim.
ctx.addPath(L)
ctx.setStrokeColor(NSColor(white: 1, alpha: 0.55).cgColor)
ctx.setLineWidth(2)
ctx.strokePath()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
