// make_icon.swift — draws the MacShift app icon with CoreGraphics.
// Usage: swift Scripts/make_icon.swift <output.png>   (1024×1024 PNG)
//
// Design: midnight graphite tile with a soft metallic sheen; two stylised
// overlapping windows; a diagonal "shift" arrow expanding the front window.

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let output = CommandLine.arguments.dropFirst().first ?? "AppIcon.png"

let space = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r, g, b, a])!
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

// macOS icon grid: 824pt tile centred in 1024 canvas.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let tilePath = roundedRect(tile, 186)

// Drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(color(0.10, 0.11, 0.14))
ctx.fillPath()
ctx.restoreGState()

// Tile body: midnight → graphite vertical gradient.
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
let body = CGGradient(colorsSpace: space, colors: [
    color(0.22, 0.24, 0.30), color(0.11, 0.12, 0.16), color(0.06, 0.07, 0.10),
] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(body, start: CGPoint(x: 512, y: tile.maxY), end: CGPoint(x: 512, y: tile.minY), options: [])

// Metallic sheen: a soft diagonal highlight band.
let sheen = CGGradient(colorsSpace: space, colors: [
    color(1, 1, 1, 0.0), color(1, 1, 1, 0.07), color(1, 1, 1, 0.0),
] as CFArray, locations: [0.3, 0.5, 0.7])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
ctx.restoreGState()

// Inner rim light.
ctx.addPath(roundedRect(tile.insetBy(dx: 2, dy: 2), 184))
ctx.setStrokeColor(color(1, 1, 1, 0.12))
ctx.setLineWidth(4)
ctx.strokePath()

// Back window: outline only, offset up-left.
let back = CGRect(x: 228, y: 432, width: 400, height: 300)
ctx.addPath(roundedRect(back, 44))
ctx.setFillColor(color(1, 1, 1, 0.06))
ctx.fillPath()
ctx.addPath(roundedRect(back, 44))
ctx.setStrokeColor(color(0.78, 0.81, 0.88, 0.55))
ctx.setLineWidth(14)
ctx.strokePath()

// Front window: brushed-silver panel with title bar.
let front = CGRect(x: 360, y: 272, width: 440, height: 330)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0, 0, 0, 0.45))
ctx.addPath(roundedRect(front, 48))
ctx.setFillColor(color(0.85, 0.87, 0.91))
ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(roundedRect(front, 48))
ctx.clip()
let metal = CGGradient(colorsSpace: space, colors: [
    color(0.97, 0.98, 1.0), color(0.80, 0.83, 0.88), color(0.70, 0.73, 0.79),
] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(metal, start: CGPoint(x: 0, y: front.maxY), end: CGPoint(x: 0, y: front.minY), options: [])
// Title bar separator.
ctx.setFillColor(color(0.10, 0.12, 0.16, 0.12))
ctx.fill(CGRect(x: front.minX, y: front.maxY - 74, width: front.width, height: 4))
ctx.restoreGState()

// Neutral "traffic light" dots (monochrome: no Apple UI imitation).
for i in 0..<3 {
    let d: CGFloat = 26
    let x = front.minX + 40 + CGFloat(i) * 42
    ctx.setFillColor(color(0.30, 0.33, 0.40, i == 2 ? 0.9 : 0.45))
    ctx.fillEllipse(in: CGRect(x: x, y: front.maxY - 50, width: d, height: d))
}

// Shift arrow: from the window centre to its upper-right corner, extending
// beyond it — "maximize / shift".
ctx.saveGState()
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let accent = color(0.30, 0.62, 1.0)
ctx.setStrokeColor(accent)
ctx.setShadow(offset: .zero, blur: 18, color: color(0.30, 0.62, 1.0, 0.55))
ctx.setLineWidth(34)
let start = CGPoint(x: 520, y: 380)
let tip = CGPoint(x: 718, y: 548)
ctx.move(to: start)
ctx.addLine(to: tip)
ctx.strokePath()
ctx.move(to: CGPoint(x: tip.x - 118, y: tip.y))
ctx.addLine(to: tip)
ctx.addLine(to: CGPoint(x: tip.x, y: tip.y - 118))
ctx.strokePath()
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: output))
print("wrote \(output)")
