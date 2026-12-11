//
//  NotchSnapshots.swift
//  Luma
//
//  Development aid: `Luma --snapshot <folder>` renders the compact notch
//  activities to PNG files (with the physical notch outlined in red) and
//  exits, so layouts can be checked without opening anything on screen.
//

import AppKit
import SwiftUI

enum NotchSnapshots {
    @MainActor
    static func run(to folder: String) {
        let notch = CGRect(x: 645.5, y: 924, width: 179, height: 32)
        let geometry = IslandGeometry(notch: notch, screenTop: 956)
        let cases: [(String, NotchActivity)] = [
            ("lock", .locked),
            ("music", .music),
            ("airpods", .airpods(AirPodsInfo(name: "AirPods Pro", symbol: "airpods.pro", battery: 72, caseBattery: 90))),
            ("charging", .battery(.charging(lowPower: false), level: 86)),
            ("lowpower", .battery(.lowPower, level: 41)),
            ("lowbattery", .battery(.lowBattery, level: 9)),
            ("volume", .hud(.volume)),
        ]
        // The 3D AirPods at a few angles (SceneKit views don't show in
        // ImageRenderer, so the scene is rendered on its own).
        let angles: [Float] = [0, 0.6, 1.4, 2.4, 3.3]
        let frames = angles.map { AirPods3D.render(pro: true, angle: $0, size: CGSize(width: 240, height: 240)) }
        let strip = NSImage(size: NSSize(width: 240 * CGFloat(frames.count), height: 240))
        strip.lockFocus()
        NSColor.black.setFill(); NSRect(origin: .zero, size: strip.size).fill()
        for (k, f) in frames.enumerated() { f.draw(in: NSRect(x: CGFloat(k) * 240, y: 0, width: 240, height: 240)) }
        strip.unlockFocus()
        if let tiff = strip.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("airpods3d.png"))
        }
        for (name, activity) in cases {
            let model = IslandModel(geometry: geometry)
            model.activity = activity
            model.setShape(activity.shape(geometry.compactStyle))
            let size = geometry.size(activity.shape(geometry.compactStyle))
            let width = size.width + 2 * model.ear
            let view = ZStack(alignment: .top) {
                Color(white: 0.35)
                IslandView(model: model, media: MediaController.shared, camera: CameraMirror())
                Rectangle().stroke(Color.red, lineWidth: 1)
                    .frame(width: notch.width, height: notch.height)
            }
            .frame(width: width + 20, height: size.height + 10)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 3
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { continue }
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
    }
}
