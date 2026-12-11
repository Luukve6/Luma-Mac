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
    case hidden, music, musicExpanded, musicVolume, unlock
    case airpods(AirPodsInfo)

    var shape: IslandShape {
        switch self {
        case .hidden: return .collapsed
        case .music: return .music
        case .musicExpanded: return .musicExpanded
        case .musicVolume: return .musicVolume
        case .unlock: return .unlock
        case .airpods: return .airpods
        }
    }

    var isPlayer: Bool { self == .musicExpanded || self == .musicVolume }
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
    /// The cover on screen and its turn: a new cover flips in (Y axis).
    @Published var artwork: NSImage?
    @Published var artFlip: Double = 0

    let audio = AudioVolume()
    var onTap: () -> Void = {}
    var onOutput: () -> Void = {}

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
        .shadow(color: .black.opacity(model.mode.isPlayer ? 0.55 : 0), radius: 14, y: 6)
        .onTapGesture { model.onTap() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private var content: some View {
        switch model.mode {
        case .hidden:
            Color.clear
        case .music:
            // Alcove: 20 pt cover 7 pt from the left, 16 × 10 pt waveform
            // 9.5 pt from the right, both centred vertically.
            HStack(spacing: 0) {
                Artwork(model: model, playing: spotify.isPlaying, corner: 5).frame(width: 20, height: 20)
                Spacer()
                WaveformBars(color: spotify.accent, playing: spotify.isPlaying).frame(width: 16, height: 10)
            }
            .padding(.leading, model.geometry.ear(.music) + 7)
            .padding(.trailing, model.geometry.ear(.music) + 9.5)
        case .musicExpanded, .musicVolume:
            // One branch for both, so opening the volume row keeps the player.
            ZStack(alignment: .topLeading) {
                MusicPlayer(model: model, spotify: spotify)
                VolumeRow(audio: model.audio)
                    .opacity(model.mode == .musicVolume ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

/// The cover: flips in when the song changes; on pause it shrinks back
/// and loses its colour, like the system's own player.
private struct Artwork: View {
    @ObservedObject var model: IslandModel
    let playing: Bool
    let corner: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(white: 0.16))
            if let image = model.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .rotation3DEffect(.degrees(model.artFlip), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
        .saturation(playing ? 1 : 0)
        .opacity(playing ? 1 : 0.6)
        .scaleEffect(playing ? 1 : 0.84)
        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: playing)
    }
}

/// Under the controls when the output button is clicked, as Alcove draws
/// it (player coordinates, pt): speaker 38/176, bar x 56–286 6 pt tall
/// centred at 176, loud speaker 304/176; the speakers step the volume.
/// Grey fill at the current level, white while it changes.
private struct VolumeRow: View {
    @ObservedObject var audio: AudioVolume
    private static let barX: CGFloat = 56, barWidth: CGFloat = 230, y: CGFloat = 176
    private static let iconGray = Color(white: 0.36)

    var body: some View {
        ZStack(alignment: .topLeading) {
            speaker("speaker.fill", x: 38) { audio.set(audio.level - 1 / 16) }
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.15))
                Capsule().fill(audio.highlighted ? Color.white : Color(white: 0.51))
                    .frame(width: max(6, Self.barWidth * CGFloat(audio.level)))
            }
            .frame(width: Self.barWidth, height: audio.highlighted ? 8 : 6)
            .animation(.easeOut(duration: 0.2), value: audio.highlighted)
            .frame(height: 24)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    audio.beginDrag()
                    audio.set(Float(value.location.x / Self.barWidth))
                }
                .onEnded { value in
                    audio.set(Float(value.location.x / Self.barWidth))
                    audio.endDrag()
                })
            .offset(x: Self.barX, y: Self.y - 12)
            speaker("speaker.wave.2.fill", x: 304) { audio.set(audio.level + 1 / 16) }
        }
        .frame(width: IslandGeometry.expandedWidth,
               height: IslandGeometry.expandedContentHeight + IslandGeometry.volumeRowHeight, alignment: .topLeading)
    }

    private func speaker(_ symbol: String, x: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(audio.highlighted ? Color.white.opacity(0.8) : Self.iconGray)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .position(x: x, y: Self.y)
    }
}

/// The open player, placed point for point as Alcove draws it on a 13"
/// MacBook Air (345 × 175 pt, measured from screen captures). Fixed
/// positions rather than stacks, so nothing pushes anything else around.
private struct MusicPlayer: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var spotify: SpotifyBridge

    private static let gray = Color(white: 0.51)

    var body: some View {
        ZStack(alignment: .topLeading) {
            Artwork(model: model, playing: spotify.isPlaying, corner: 12)
                .frame(width: 56, height: 56)
                .offset(x: 18, y: 18)

            BaselineText(spotify.track?.name ?? "Not Playing", size: 15, weight: .medium, color: .white)
                .frame(width: 199, alignment: .leading)
                .offset(x: 89.5, y: 54)
            BaselineText(spotify.track?.artist ?? "Spotify", size: 13, weight: .regular, color: Self.gray)
                .frame(width: 199, alignment: .leading)
                .offset(x: 90.5, y: 69)

            WaveformBars(color: spotify.accent, playing: spotify.isPlaying)
                .frame(width: 20, height: 10.5)
                .offset(x: 299.5, y: 40.5)

            ProgressRow(spotify: spotify)

            // Alcove keeps the icon grey and marks shuffle with a dot under it.
            ControlButton(symbol: "shuffle", size: 17.5, color: Color(white: 0.24)) { spotify.toggleShuffle() }
                .position(x: 41.5, y: 135)
            Circle().fill(Color(white: 0.24))
                .frame(width: 3, height: 3)
                .position(x: 40, y: 144.5)
                .opacity(spotify.shuffling ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: spotify.shuffling)
                .allowsHitTesting(false)
            ControlButton(symbol: "backward.fill", size: 17.5) { spotify.previous() }
                .position(x: 106.75, y: 135)
            ControlButton(symbol: spotify.isPlaying ? "pause.fill" : "play.fill", size: 27.5) { spotify.playPause() }
                .contentTransition(.symbolEffect(.replace))
                .position(x: 172.25, y: 135)
            ControlButton(symbol: "forward.fill", size: 17.5) { spotify.next() }
                .position(x: 238.75, y: 135)
            OutputButton(audio: model.audio, open: model.mode == .musicVolume) { model.onOutput() }
                .position(x: 303, y: 135)
        }
        .frame(width: IslandGeometry.expandedWidth, height: IslandGeometry.expandedContentHeight, alignment: .topLeading)
    }
}

/// A one-line text placed by its baseline: `.offset(x:, y: baseline)` puts
/// the baseline at that y (the text's top is the font's ascender above it).
private struct BaselineText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let color: Color
    init(_ text: String, size: CGFloat, weight: Font.Weight, color: Color) {
        self.text = text; self.size = size; self.weight = weight; self.color = color
    }
    var body: some View {
        Text(text)
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .offset(y: -Self.ascender(size, weight))
    }

    static func ascender(_ size: CGFloat, _ weight: Font.Weight) -> CGFloat {
        let w: NSFont.Weight
        switch weight {
        case .semibold: w = .semibold
        case .medium: w = .medium
        case .bold: w = .bold
        default: w = .regular
        }
        return NSFont.systemFont(ofSize: size, weight: w).ascender
    }
}

/// Times at baseline 97 (22.5 pt from each edge), bar from x 53 to 287 at
/// y 91, 6 pt tall: grey fill on a dark grey track, as Alcove.
private struct ProgressRow: View {
    @ObservedObject var spotify: SpotifyBridge

    var body: some View {
        // Ticks twice a second only while the player is open and playing.
        TimelineView(.periodic(from: .now, by: spotify.isPlaying ? 0.5 : 3600)) { context in
            let duration = max(1, spotify.track?.duration ?? 1)
            let position = spotify.currentPosition(at: context.date)
            ZStack(alignment: .topLeading) {
                BaselineText(Self.time(position), size: 10, weight: .medium, color: Color(white: 0.48))
                    .monospacedDigit()
                    .offset(x: 21, y: 97)
                BaselineText("-" + Self.time(max(0, duration - position)), size: 10, weight: .medium, color: Color(white: 0.48))
                    .monospacedDigit()
                    .frame(width: 60, alignment: .trailing)
                    .offset(x: 322.5 - 60, y: 97)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.15))
                    Capsule().fill(Color(white: 0.51))
                        .frame(width: max(6, 234 * CGFloat(position / duration)))
                }
                .frame(width: 234, height: 6)
                .frame(height: 16)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { value in
                    let fraction = min(1, max(0, value.location.x / 234))
                    spotify.seek(to: Double(fraction) * duration)
                })
                .offset(x: 53, y: 86)
            }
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
    var color: Color = .white
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 36)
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

/// Opens the volume row; shows the output in use (AirPods when those play).
private struct OutputButton: View {
    @ObservedObject var audio: AudioVolume
    let open: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: OutputMenu.symbol(for: audio.deviceName.isEmpty ? OutputMenu.currentName : audio.deviceName))
                .font(.system(size: 18, weight: .regular))
                .foregroundStyle(Color(white: open ? 0.5 : 0.48))
                .frame(width: 48, height: 46)
                // Alcove: a 48 × 46 pt dark tile behind it while the volume shows.
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(Color(white: 0.098)).opacity(open ? 1 : 0))
                .animation(.easeOut(duration: 0.2), value: open)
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
