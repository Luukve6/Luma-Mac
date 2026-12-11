//
//  IslandView.swift
//  MacShift
//
//  What the notch island draws: one black notch-shaped surface whose size
//  springs between states, with the content of the current state inside.
//

import AppKit
import SwiftUI
import CoreAudio

enum IslandMode: Equatable {
    case hidden, music, musicExpanded, unlock
    case airpods(AirPodsInfo)

    var shape: IslandShape {
        switch self {
        case .hidden: return .collapsed
        case .music: return .music
        case .musicExpanded: return .musicExpanded
        case .unlock: return .unlock
        case .airpods: return .airpods
        }
    }
}

final class IslandModel: ObservableObject {
    @Published var geometry: IslandGeometry
    @Published var mode: IslandMode = .hidden
    @Published var size: CGSize
    @Published var radius: CGFloat
    @Published var ear: CGFloat
    @Published var contentOpacity: Double = 0
    @Published var unlocked = false
    @Published var bounce = 0

    var onTap: () -> Void = {}

    init(geometry: IslandGeometry) {
        self.geometry = geometry
        size = geometry.size(.collapsed)
        radius = geometry.radius(.collapsed)
        ear = geometry.ear(.collapsed)
    }

    func setShape(_ shape: IslandShape) {
        size = geometry.size(shape)
        radius = geometry.radius(shape)
        ear = geometry.ear(shape)
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var spotify: SpotifyBridge

    var body: some View {
        let outline = NotchShape(bottomRadius: model.radius, ear: model.ear)
        ZStack(alignment: .top) {
            outline.fill(Color.black)
            content
                .frame(width: model.geometry.size(model.mode.shape).width,
                       height: model.geometry.size(model.mode.shape).height)
                .opacity(model.contentOpacity)
                .blur(radius: (1 - model.contentOpacity) * 6)
        }
        .frame(width: model.size.width + 2 * model.ear, height: model.size.height, alignment: .top)
        .clipShape(outline)
        .contentShape(outline)
        // Alcove lifts the open player off the page with a soft shadow.
        .shadow(color: .black.opacity(model.mode == .musicExpanded ? 0.55 : 0), radius: 14, y: 6)
        .onTapGesture { model.onTap() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        let h = model.geometry.h
        switch model.mode {
        case .hidden:
            Color.clear
        case .music:
            // Alcove: 20 pt cover 7 pt from the left, 16 × 10 pt waveform
            // 9.5 pt from the right, both centred vertically.
            HStack(spacing: 0) {
                Artwork(image: spotify.artwork, corner: 5).frame(width: 20, height: 20)
                Spacer()
                WaveformBars(color: spotify.accent, playing: spotify.isPlaying).frame(width: 16, height: 10)
            }
            .padding(.leading, model.geometry.ear(.music) + 7)
            .padding(.trailing, model.geometry.ear(.music) + 9.5)
        case .musicExpanded:
            MusicPlayer(spotify: spotify, topInset: max(14, h - 14))
        case .unlock:
            HStack {
                Image(systemName: model.unlocked ? "lock.open.fill" : "lock.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 20)
                Spacer()
            }
            .padding(.leading, model.geometry.ear(.unlock) + 11)
        case .airpods(let info):
            // Alcove: spinning AirPods ~13.5 pt tall 11 pt from the left; a
            // 17 pt battery ring (3 pt, #77DB89) 8.5 pt from the right.
            HStack(spacing: 0) {
                SpinningSymbol(name: info.symbol)
                Spacer()
                BatteryRing(level: info.battery)
            }
            .padding(.leading, model.geometry.ear(.airpods) + 11)
            .padding(.trailing, model.geometry.ear(.airpods) + 8.5)
        }
    }
}

private struct SpinningSymbol: View {
    let name: String
    var body: some View {
        // Driven by the clock, so it stops costing anything when it goes.
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Image(systemName: name)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.white)
                .rotation3DEffect(.degrees(sin(t * 2.1) * 55), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        }
        .frame(width: 22, height: 20)
    }
}

private struct BatteryRing: View {
    let level: Int?
    var body: some View {
        let fraction = CGFloat(level ?? 0) / 100
        let color = (level ?? 100) <= 20 ? Color(red: 1, green: 0.27, blue: 0.23) : Color(red: 0x77 / 255, green: 0xDB / 255, blue: 0x89 / 255)
        ZStack {
            Circle().stroke(color.opacity(0.22), lineWidth: 3)
            Circle().trim(from: 0, to: fraction)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.6), value: fraction)
        }
        .frame(width: 14, height: 14)   // 17 pt outside the stroke
        .frame(width: 17, height: 17)
    }
}

private struct Artwork: View {
    let image: NSImage?
    let corner: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(white: 0.16))
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// The open player, laid out to Alcove's measurements (pt, 345 × 175):
/// cover 56 at 18/18, titles bottom-aligned 16 to its right, waveform
/// 22 × 11 at 25.5 from the right, a 6 pt progress bar centred at y 93.75,
/// and five controls centred at y 135, 65.5 apart.
private struct MusicPlayer: View {
    @ObservedObject var spotify: SpotifyBridge
    let topInset: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 16) {
                Artwork(image: spotify.artwork, corner: 10).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 1) {
                    Text(spotify.track?.name ?? "Not Playing")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(spotify.track?.artist ?? "Spotify")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.5)).lineLimit(1)
                }
                .padding(.bottom, 2)
                Spacer(minLength: 8)
                WaveformBars(color: spotify.accent, playing: spotify.isPlaying)
                    .frame(width: 22, height: 11)
                    .frame(height: 56, alignment: .top)
                    .padding(.top, 22)
            }
            .padding(.top, 18)
            .padding(.leading, 18)
            .padding(.trailing, 25.5)

            ProgressRow(spotify: spotify)
                .frame(height: 14)
                .padding(.top, 12.75)
                .padding(.horizontal, 21.5)

            HStack(spacing: 0) {
                ControlButton(symbol: "shuffle", size: 17, dimmed: !spotify.shuffling) { spotify.toggleShuffle() }
                ControlButton(symbol: "backward.fill", size: 21) { spotify.previous() }
                ControlButton(symbol: spotify.isPlaying ? "pause.fill" : "play.fill", size: 28) { spotify.playPause() }
                    .contentTransition(.symbolEffect(.replace))
                ControlButton(symbol: "forward.fill", size: 21) { spotify.next() }
                OutputButton()
            }
            .padding(.top, 18.25)
            .padding(.leading, 8.75)
            Spacer(minLength: 0)
        }
    }
}

private struct ProgressRow: View {
    @ObservedObject var spotify: SpotifyBridge

    var body: some View {
        // Ticks twice a second only while the player is open and playing.
        TimelineView(.periodic(from: .now, by: spotify.isPlaying ? 0.5 : 3600)) { context in
            let duration = max(1, spotify.track?.duration ?? 1)
            let position = spotify.currentPosition(at: context.date)
            HStack(spacing: 10) {
                Text(Self.time(position)).lineLimit(1).fixedSize()
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.2))
                        Capsule().fill(Color.white.opacity(0.75))
                            .frame(width: geo.size.width * CGFloat(position / duration))
                    }
                    .frame(height: 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                        let fraction = min(1, max(0, value.location.x / max(1, geo.size.width)))
                        spotify.seek(to: Double(fraction) * duration)
                    })
                }
.frame(height: 14)
                Text("-" + Self.time(max(0, duration - position))).lineLimit(1).fixedSize()
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.55))
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var dimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white.opacity(dimmed ? 0.35 : 1))
                .frame(width: 65.5, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Picks the Mac's audio output, like the system's own player.
private struct OutputButton: View {
    var body: some View {
        Button {
            OutputMenu.shared.show()
        } label: {
            Image(systemName: OutputMenu.symbol(for: OutputMenu.currentName))
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.white.opacity(0.45))
                .frame(width: 65.5, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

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

    func show() {
        let menu = NSMenu()
        let current = AudioOutputs.defaultDevice
        for device in AudioOutputs.all() {
            let item = NSMenuItem(title: device.name, action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(device.id)
            item.state = device.id == current ? .on : .off
            item.image = NSImage(systemSymbolName: Self.symbol(for: device.name), accessibilityDescription: nil)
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

/// Five bars bouncing in the cover's color. Core Animation runs them in
/// the render server, so they cost MacShift nothing while they play.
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
