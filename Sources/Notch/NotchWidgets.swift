//
//  NotchWidgets.swift
//  Luma
//
//  The waveform and the audio output menu.
//

import AppKit
import CoreAudio
import SwiftUI

final class OutputMenu: NSObject {
    static let shared = OutputMenu()
    /// True while the menu is up (the player must not close under it).
    private(set) static var isShowing = false

    static var currentName: String {
        let id = AudioOutputs.defaultDevice
        return AudioOutputs.all().first { $0.id == id }?.name ?? ""
    }

    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpods.pro" }
        if n.contains("airpods") { return "airpods" }
        if n.contains("headphone") || n.contains("koptelefoon") { return "headphones" }
        if n.contains("display") || n.contains("hdmi") || n.contains("hp ") { return "display" }
        return "laptopcomputer"
    }

    /// The Mac's own model picture for its built-in output (speakers,
    /// "MacBook Air-luidsprekers" …); nil for every other device.
    static func macIcon(for name: String) -> NSImage? {
        symbol(for: name) == "laptopcomputer" ? NSImage(named: NSImage.computerName) : nil
    }

    func show() {
        let menu = NSMenu()
        let current = AudioOutputs.defaultDevice
        for device in AudioOutputs.all() {
            let item = NSMenuItem(title: device.name, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(device.id)
            item.state = device.id == current ? .on : .off
            if let mac = Self.macIcon(for: device.name)?.copy() as? NSImage {
                mac.size = NSSize(width: 18, height: 18)
                item.image = mac
            } else {
                item.image = NSImage(systemSymbolName: Self.symbol(for: device.name), accessibilityDescription: nil)
            }
            menu.addItem(item)
        }
        Self.isShowing = true
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)   // returns when the menu closes
        Self.isShowing = false
    }

    @objc private func pick(_ item: NSMenuItem) {
        AudioOutputs.setDefault(AudioDeviceID(item.tag))
    }
}

struct WaveformBars: NSViewRepresentable {
    var color: NSColor
    var playing: Bool

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.update(color: color, playing: playing) }

    final class BarsView: NSView {
        private var bars: [CALayer] = []
        private var isPlaying: Bool?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            for _ in 0..<5 {
                let bar = CALayer()
                bar.cornerRadius = 1.25
                layer?.addSublayer(bar)
                bars.append(bar)
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let w: CGFloat = 2.5
            let gap = (bounds.width - w * CGFloat(bars.count)) / CGFloat(bars.count - 1)
            for (i, bar) in bars.enumerated() {
                bar.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
                bar.position = CGPoint(x: CGFloat(i) * (w + gap) + w / 2, y: bounds.midY)
            }
            CATransaction.commit()
        }

        func update(color: NSColor, playing: Bool) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bars.forEach { $0.backgroundColor = color.withAlphaComponent(0.9).cgColor }
            CATransaction.commit()
            guard playing != isPlaying else { return }
            isPlaying = playing
            let rests: [CGFloat] = [0.35, 0.6, 0.45, 0.7, 0.4]
            for (i, bar) in bars.enumerated() {
                bar.removeAllAnimations()
                if playing {
                    bar.transform = CATransform3DIdentity
                    let a = CABasicAnimation(keyPath: "transform.scale.y")
                    a.fromValue = 0.25
                    a.toValue = 1.0
                    a.duration = [0.42, 0.33, 0.51, 0.38, 0.46][i]
                    a.autoreverses = true
                    a.repeatCount = .infinity
                    a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    a.beginTime = CACurrentMediaTime() + Double(i) * 0.07
                    bar.add(a, forKey: "wave")
                } else {
                    bar.transform = CATransform3DMakeScale(1, rests[i] * 0.5, 1)
                }
            }
        }
    }
}
