//
//  NotchView.swift
//  Luma
//
//  What the notch draws: one black notch-shaped surface whose size, corner
//  radius and fillets spring between states (always from where they are
//  on screen, so interrupted transitions redirect smoothly), with the
//  content of the current activity inside. Content of the old activity
//  fades out as the shape changes; the new one fades in once there is room.
//

import AppKit
import AVFoundation
import SwiftUI

/// Notch outline: flush with the top edge, concave fillets ("ears") where it
/// meets the edge, rounded bottom corners. The rect includes the ears.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var ear: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, ear) }
        set { bottomRadius = newValue.first; ear = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let e = max(0, min(ear, rect.height / 2, rect.width / 4))
        let body = CGRect(x: rect.minX + e, y: rect.minY, width: rect.width - 2 * e, height: rect.height)
        let r = max(0, min(bottomRadius, body.width / 2, body.height - e))
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: body.minX, y: rect.minY + e), control: CGPoint(x: body.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: body.minX, y: body.maxY - r))
        p.addArc(tangent1End: CGPoint(x: body.minX, y: body.maxY), tangent2End: CGPoint(x: body.minX + r, y: body.maxY), radius: r)
        p.addLine(to: CGPoint(x: body.maxX - r, y: body.maxY))
        p.addArc(tangent1End: CGPoint(x: body.maxX, y: body.maxY), tangent2End: CGPoint(x: body.maxX, y: body.maxY - r), radius: r)
        p.addLine(to: CGPoint(x: body.maxX, y: rect.minY + e))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: body.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Everything the notch view draws from. Changed only by NotchStateManager.
final class IslandModel: ObservableObject {
    @Published var geometry: IslandGeometry
    @Published var activity: NotchActivity = .idle
    /// Width and height animate apart: opening widens first, then drops.
    @Published var width: CGFloat
    @Published var height: CGFloat
    var size: CGSize { CGSize(width: width, height: height) }
    @Published var radius: CGFloat
    @Published var ear: CGFloat
    /// The lock opens (unlock animation).
    @Published var unlocked = false
    /// The cover on screen and its turn: a new cover flips in (Y axis).
    @Published var artwork: NSImage?
    @Published var artFlip: Double = 0
    /// Which control the pointer is on (hover backgrounds).
    @Published var hovered: String?
    /// Selfie: shutter flash and the confirmation after a photo.
    @Published var flash: Double = 0
    @Published var selfieToast: NotchToast?

    var onTap: () -> Void = {}
    var onOutput: () -> Void = {}

    init(geometry: IslandGeometry) {
        self.geometry = geometry
        width = geometry.size(.collapsed).width
        height = geometry.size(.collapsed).height
        radius = geometry.radius(.collapsed)
        ear = geometry.ear(.collapsed)
    }

    func setShape(_ shape: IslandShape) {
        width = geometry.size(shape).width
        height = geometry.size(shape).height
        radius = geometry.radius(shape)
        ear = geometry.ear(shape)
    }

    /// Where each control is, in the window's top-left coordinates. Luma is
    /// never the active app, where SwiftUI's own hover tracking is
    /// unreliable, so the window finds the control under the pointer
    /// itself on every mouse move (see `pointer(at:)`).
    var hoverRects: [String: CGRect] = [:]

    func pointer(at point: CGPoint?) {
        var id: String?
        if let point {
            id = hoverRects.first { $0.value.contains(point) }?.key
        }
        if id != hovered { hovered = id }
    }
}

/// Collects the controls' frames for the window's own hover tracking.
struct HoverRectsKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Registers this view's frame as hover target `id`.
    func hoverTarget(_ id: String) -> some View {
        background(GeometryReader { g in
            Color.clear.preference(key: HoverRectsKey.self, value: [id: g.frame(in: .global)])
        })
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    let media: MediaController
    let camera: CameraMirror

    var body: some View {
        let outline = NotchShape(bottomRadius: model.radius, ear: model.ear)
        let shape = model.activity.shape(model.geometry.compactStyle)
        let contentSize = model.geometry.size(shape)
        ZStack(alignment: .top) {
            outline.fill(Color.black)
            ZStack(alignment: .top) {
                content
                    .frame(width: contentSize.width, height: contentSize.height, alignment: .top)
                    .id(model.activity.contentKind)
                    .transition(NotchAnimation.contentTransition)
            }
            .frame(width: model.size.width + 2 * model.ear, height: model.size.height, alignment: .top)
        }
        .frame(width: model.size.width + 2 * model.ear, height: model.size.height, alignment: .top)
        .clipShape(outline)
        // A fine light edge all round, as on the Dynamic Island; not along
        // the screen's top edge.
        .overlay(outline.stroke(Color.white.opacity(0.16), lineWidth: 1.5)
            .clipShape(outline)
            .mask(VStack(spacing: 0) { Color.clear.frame(height: 1); Color.black })
            .allowsHitTesting(false))
        .contentShape(outline)
        // The open player and the selfie lift off the page with a soft shadow.
        .shadow(color: .black.opacity(model.activity.isPlayer || model.activity == .selfie ? 0.5 : 0), radius: 14, y: 6)
        .onTapGesture { model.onTap() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onPreferenceChange(HoverRectsKey.self) { rects in model.hoverRects = rects }
    }

    @ViewBuilder private var content: some View {
        let g = model.geometry
        switch model.activity {
        case .idle:
            Color.clear
        case .music:
            MusicCompact(model: model, media: media)
        case .musicExpanded:
            ZStack(alignment: .topLeading) {
                MusicPlayerView(model: model, media: media)
                VolumeRow(model: model, audio: SystemAudio.shared)
                    .opacity(model.activity == .musicExpanded(volumeRow: true) ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: model.activity)
            }
        case .selfie:
            SelfieContent(model: model, camera: camera)
        case .locked, .unlocking:
            WingRow(geometry: g, shape: .compact) {
                Image(systemName: model.unlocked ? "lock.open.fill" : "lock.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
            } right: { EmptyView() }
        case .airpods(let info):
            WingRow(geometry: g, shape: .compact) {
                TurningAirPods(symbol: info.symbol)
            } right: {
                BatteryRing(level: info.battery)
            }
        case .battery(let notice, let level):
            BatteryStatus(notice: notice, level: level, geometry: g)
        case .hud(let kind):
            HUDContent(kind: kind, geometry: g)
        case .toast(let toast):
            VStack {
                Spacer(minLength: 0)
                ToastLabel(toast: toast)
                    .padding(.bottom, 7)
            }
        }
    }
}

// MARK: - Animation

enum NotchAnimation {
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The spring for a change of shape. Opening (growing), closing
    /// (shrinking) and switching between activities have their own speed;
    /// "spring intensity" trades damping (0.95 … 0.75) for liveliness.
    static func shape(from: IslandShape, to: IslandShape, geometry: IslandGeometry) -> Animation {
        let s = NotchSettings.shared
        if reduceMotion { return .easeInOut(duration: 0.2) }
        let a = geometry.size(from), b = geometry.size(to)
        let speed: Double
        if from == .collapsed { speed = s[.openSpeed] }
        else if to == .collapsed { speed = s[.closeSpeed] }
        else if b.width * b.height >= a.width * a.height { speed = s[.transitionSpeed] * (s[.openSpeed] + 1) / 2 }
        else { speed = s[.transitionSpeed] * (s[.closeSpeed] + 1) / 2 }
        let damping = 0.95 - 0.2 * s[.springIntensity]
        let closing = to == .collapsed
        return .spring(response: (closing ? 0.42 : 0.38) / speed, dampingFraction: closing ? min(1, damping + 0.06) : damping)
    }

    /// Old content goes quickly; new content comes in a moment later, out
    /// of a slight blur and scale, once the shape has room for it.
    static var contentTransition: AnyTransition {
        if reduceMotion { return .opacity.animation(.easeInOut(duration: 0.15)) }
        let speed = NotchSettings.shared[.transitionSpeed]
        return .asymmetric(
            insertion: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeOut(duration: 0.26 / speed).delay(0.09 / speed)),
            removal: .modifier(active: BlurFade(amount: 1), identity: BlurFade(amount: 0))
                .animation(.easeOut(duration: 0.12 / speed)))
    }

    /// The short sideways step before the notch drops open.
    static var nudge: Animation {
        .spring(response: 0.2 / NotchSettings.shared[.openSpeed], dampingFraction: 0.82)
    }
    static var nudgeDelay: Double { 0.07 / NotchSettings.shared[.openSpeed] }

    static var hover: Animation {
        reduceMotion ? .linear(duration: 0.1) : .easeOut(duration: 0.16 / NotchSettings.shared[.hoverSpeed])
    }
}

private struct BlurFade: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: 6 * amount)
            .scaleEffect(1 - 0.06 * amount, anchor: .top)
    }
}

// MARK: - Shared controls

/// One button style for every control in the notch: a soft dark-grey
/// rounded background on hover that fades in and out, and a gentle press
/// that springs back on release.
struct NotchButton<Label: View>: View {
    @ObservedObject var model: IslandModel
    let id: String
    /// Always square: the hover tile is a rounded square.
    var side: CGFloat = 40
    var corner: CGFloat = 12
    var showsHover = true
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action) {
            label()
                .frame(width: side, height: side)
                .background(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .fill(Color(white: 0.16))
                        .opacity(showsHover && model.hovered == id ? 1 : 0)
                        .animation(NotchAnimation.hover, value: model.hovered == id))
                .contentShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .hoverTarget(id)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: configuration.isPressed)
    }
}

/// A capsule bar: grey track, fill at `value`; thicker and white while it
/// is being used. Dragging or clicking reports the new value.
struct NotchSlider: View {
    @ObservedObject var model: IslandModel
    let id: String
    let value: Double
    let width: CGFloat
    var active = false
    var fill = Color(white: 0.51)
    let onChange: (Double, _ ended: Bool) -> Void

    var body: some View {
        let lit = active || model.hovered == id
        ZStack(alignment: .leading) {
            Capsule().fill(Color(white: 0.15))
            Capsule().fill(active ? Color.white : fill)
                .frame(width: max(6, width * CGFloat(min(1, max(0, value)))))
        }
        .frame(width: width, height: lit ? 8 : 6)
        .animation(NotchAnimation.hover, value: lit)
        .frame(height: 22)
        .contentShape(Rectangle())
        .hoverTarget(id)
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { onChange(Double($0.location.x / width), false) }
            .onEnded { onChange(Double($0.location.x / width), true) })
    }
}

/// The cover: flips in when the song changes; on pause it shrinks back and
/// loses its colour, like the system's own player. Without artwork, the
/// player app's icon on a dark tile.
private struct Artwork: View {
    @ObservedObject var model: IslandModel
    let playing: Bool
    let appIcon: NSImage?
    let corner: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(Color(white: 0.16))
            if let image = model.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else if let appIcon {
                Image(nsImage: appIcon).resizable().aspectRatio(contentMode: .fit).padding(corner * 0.35)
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

// MARK: - Music

private struct MusicCompact: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController

    var body: some View {
        let g = model.geometry
        let icon = g.metrics.iconSize
        switch g.compactStyle {
        case .full:
            WingRow(geometry: g, shape: .music) {
                Artwork(model: model, playing: media.isPlaying, appIcon: media.appIcon, corner: 5)
                    .frame(width: icon, height: icon)
            } right: {
                WaveformBars(color: media.accent, playing: media.isPlaying).frame(width: 16, height: 10)
            }
        case .waveOnly:
            HStack(spacing: 0) {
                Circle().fill(Color(nsColor: media.accent)).frame(width: 5, height: 5)
                    .opacity(media.isPlaying ? 1 : 0.4)
                Spacer()
                WaveformBars(color: media.accent, playing: media.isPlaying).frame(width: 12, height: 9)
            }
            .padding(.horizontal, g.ear(.music) + (g.musicWing - 12) / 2)
            .frame(height: g.size(.music).height)
        case .under:
            // No room beside the notch: a strip under the menu bar instead
            // of over its menus.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Artwork(model: model, playing: media.isPlaying, appIcon: media.appIcon, corner: 3)
                        .frame(width: 11, height: 11)
                    WaveformBars(color: media.accent, playing: media.isPlaying).frame(width: 14, height: 8)
                }
                .padding(.bottom, 3)
            }
        }
    }
}

/// The open player, placed point for point as Alcove draws it on a 13"
/// MacBook Air (345 × 175 pt), scaled by the user's sizes. Fixed positions
/// rather than stacks, so nothing pushes anything else around.
private struct MusicPlayerView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var media: MediaController

    private static let gray = Color(white: 0.51)

    var body: some View {
        let m = model.geometry.metrics
        let width = model.geometry.size(.musicExpanded).width
        let art = m.artworkSize
        let pad = m.contentPadding
        let textX = pad + art + 15.5
        let caps = media.capabilities
        ZStack(alignment: .topLeading) {
            Artwork(model: model, playing: media.isPlaying, appIcon: media.appIcon, corner: 12)
                .frame(width: art, height: art)
                .offset(x: pad, y: pad)

            BaselineText(media.track?.title ?? "Not Playing", size: 15, weight: .medium, color: .white)
                .frame(width: width - textX - 56, alignment: .leading)
                .offset(x: textX, y: pad + art - 20)
            BaselineText(media.track?.artist.isEmpty == false ? media.track!.artist : media.appName,
                         size: 13, weight: .regular, color: Self.gray)
                .frame(width: width - textX - 56, alignment: .leading)
                .offset(x: textX + 1, y: pad + art - 5)

            WaveformBars(color: media.accent, playing: media.isPlaying)
                .frame(width: 20, height: 10.5)
                .offset(x: width - 45.5, y: pad + 22.5)

            ProgressRow(model: model, media: media, width: width, top: pad + art)

            controls(width: width, caps: caps, y: pad + art + 61)
        }
        .frame(width: width, height: model.geometry.size(.musicExpanded).height, alignment: .topLeading)
    }

    /// Five fixed places: play exactly in the middle with previous and
    /// next beside it, one extra on each side (shuffle left, output right).
    /// A button the player can't serve leaves its place empty, so the
    /// middle three never move.
    @ViewBuilder private func controls(width: CGFloat, caps: MediaCapabilities, y: CGFloat) -> some View {
        let first: CGFloat = 41.5
        let mid = width / 2
        let step = (mid - first) / 2
        ForEach(slotIDs(caps), id: \.self) { slot in
            control(slot)
                .position(x: mid + CGFloat(Self.place[slot] ?? 0) * step, y: y)
        }
    }

    private static let place: [String: Int] = ["shuffle": -2, "previous": -1, "play": 0, "next": 1, "output": 2]

    private func slotIDs(_ caps: MediaCapabilities) -> [String] {
        var ids: [String] = []
        if caps.contains(.shuffle) { ids.append("shuffle") }
        if caps.contains(.skip) { ids += ["previous", "next"] }
        return ids + ["play", "output"]
    }

    @ViewBuilder private func control(_ slot: String) -> some View {
        switch slot {
        case "shuffle":
            ZStack {
                NotchButton(model: model, id: "shuffle", action: { media.toggleShuffle() }) {
                    Image(systemName: "shuffle").font(.system(size: 17.5, weight: .semibold))
                        .foregroundStyle(Color(white: media.shuffling ? 0.62 : 0.24))
                }
                // Alcove marks shuffle with a dot under the icon.
                Circle().fill(Color(white: 0.5)).frame(width: 3, height: 3)
                    .offset(y: 10)
                    .opacity(media.shuffling ? 1 : 0)
                    .animation(.easeOut(duration: 0.2), value: media.shuffling)
                    .allowsHitTesting(false)
            }
        case "previous":
            NotchButton(model: model, id: "previous", action: { media.previous() }) {
                Image(systemName: "backward.fill").font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.white)
            }
        case "play":
            NotchButton(model: model, id: "play", side: 44, action: { media.playPause() }) {
                Image(systemName: media.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: 27.5, weight: .semibold)).foregroundStyle(.white)
            }
        case "next":
            NotchButton(model: model, id: "next", action: { media.next() }) {
                Image(systemName: "forward.fill").font(.system(size: 17.5, weight: .semibold)).foregroundStyle(.white)
            }
        default:
            OutputButton(model: model, audio: SystemAudio.shared)
        }
    }
}

/// Opens the volume row; shows the output in use (AirPods when those play),
/// on a dark tile while the row is open (as Alcove).
private struct OutputButton: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var audio: SystemAudio
    var body: some View {
        let open = model.activity == .musicExpanded(volumeRow: true)
        NotchButton(model: model, id: "output", side: 46, corner: 15,
                    action: { model.onOutput() }) {
            let name = audio.deviceName.isEmpty ? OutputMenu.currentName : audio.deviceName
            let symbol = OutputMenu.symbol(for: name)
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.system(size: symbol == "macbook" ? 20 : 18, weight: .regular))
                .foregroundStyle(Color(white: open ? 0.8 : 0.72))
        }
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(Color(white: 0.098)).opacity(open ? 1 : 0)
            .animation(.easeOut(duration: 0.2), value: open))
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

/// Times and the scrubbable progress bar. Only this row ticks (twice a
/// second while playing), so the rest of the player isn't redrawn.
private struct ProgressRow: View {
    @ObservedObject var model: IslandModel
    let media: MediaController
    let width: CGFloat
    let top: CGFloat
    @ObservedObject private var scrub = ScrubState.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: media.isPlaying ? 0.5 : 3600)) { context in
            let duration = max(1, media.track?.duration ?? 1)
            let position = scrub.value.map { $0 * duration } ?? media.currentPosition(at: context.date)
            let barWidth = width - 111
            ZStack(alignment: .topLeading) {
                BaselineText(Self.time(position), size: 10, weight: .medium, color: Color(white: 0.48))
                    .monospacedDigit()
                    .offset(x: 21, y: top + 23)
                BaselineText("-" + Self.time(max(0, duration - position)), size: 10, weight: .medium, color: Color(white: 0.48))
                    .monospacedDigit()
                    .frame(width: 60, alignment: .trailing)
                    .offset(x: width - 22.5 - 60, y: top + 23)
                NotchSlider(model: model, id: "progress", value: position / duration, width: barWidth,
                            active: scrub.value != nil) { value, ended in
                    guard media.capabilities.contains(.seek) else { return }
                    let v = min(1, max(0, value))
                    if ended { scrub.value = nil; media.seek(to: v * duration) } else { scrub.value = v }
                }
                .offset(x: 53, y: top + 9)
            }
        }
    }

    static func time(_ seconds: Double) -> String {
        let s = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Where the progress bar is being dragged (nil when it isn't).
final class ScrubState: ObservableObject {
    static let shared = ScrubState()
    @Published var value: Double?
}

/// Under the controls when the output button is clicked, as Alcove draws
/// it: small speaker, a bar as wide as the progress bar, loud speaker. The
/// speakers step the volume; the bar is white while it changes.
private struct VolumeRow: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var audio: SystemAudio

    var body: some View {
        let g = model.geometry
        let width = g.size(.musicExpanded).width
        let y = g.size(.musicExpanded).height + 1
        let barWidth = width - 115
        ZStack(alignment: .topLeading) {
            NotchButton(model: model, id: "volDown", side: 26, corner: 8,
                        action: { audio.step(up: false, fine: false) }) {
                Image(systemName: "speaker.fill").font(.system(size: 11)).foregroundStyle(Color(white: 0.36))
            }
            .position(x: 38, y: y)
            NotchSlider(model: model, id: "volume", value: Double(audio.muted ? 0 : audio.level), width: barWidth,
                        active: audio.highlighted) { value, ended in
                if ended { audio.endDrag() } else { audio.beginDrag() }
                audio.set(Float(value))
            }
            .offset(x: 56, y: y - 11)
            NotchButton(model: model, id: "volUp", side: 26, corner: 8,
                        action: { audio.step(up: true, fine: false) }) {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11)).foregroundStyle(Color(white: 0.36))
            }
            .position(x: width - 41, y: y)
        }
        .frame(width: width, height: g.size(.musicVolume).height, alignment: .topLeading)
    }
}

// MARK: - HUD

/// Volume or brightness beside the notch: the icon in the left wing, a
/// small bar in the right one. The notch itself stays the black middle.
private struct HUDContent: View {
    let kind: HUDKind
    let geometry: IslandGeometry
    @ObservedObject var audio = SystemAudio.shared
    @ObservedObject var brightness = BrightnessLevel.shared

    var body: some View {
        let g = geometry
        let wing = g.metrics.hudWing
        let barWidth = max(20, wing - 22)
        let value: Double = kind == .volume ? (audio.muted ? 0 : Double(audio.level)) : Double(brightness.level)
        HStack(spacing: 0) {
            Image(systemName: symbol(value))
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: wing - 6)
            Spacer(minLength: 0)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.22))
                Capsule().fill(Color.white)
                    .frame(width: max(4, barWidth * CGFloat(value)))
                    .animation(.spring(response: 0.28, dampingFraction: 0.9), value: value)
            }
            .frame(width: barWidth, height: 5)
            .padding(.trailing, (wing - barWidth) / 2 - 2)
        }
        .padding(.horizontal, g.ear(.hud))
        .frame(height: g.size(.hud).height)
    }

    private func symbol(_ value: Double) -> String {
        if kind == .brightness { return value < 0.5 ? "sun.min.fill" : "sun.max.fill" }
        if audio.muted || value <= 0.001 { return "speaker.slash.fill" }
        if value < 0.34 { return "speaker.wave.1.fill" }
        if value < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}

// MARK: - Toasts

/// The notch's short messages, in the style of the photo confirmation.
struct ToastLabel: View {
    let toast: NotchToast
    var body: some View {
        Label(toast.text, systemImage: toast.symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.1)))
    }
}

// MARK: - Selfie

private struct SelfieContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var camera: CameraMirror

    var body: some View {
        let preview = model.geometry.selfiePreview
        let corner = max(8, model.geometry.radius(.selfie) - model.geometry.metrics.selfieInset)
        ZStack {
            Color(white: 0.06)
            CameraPreview(session: camera.session, mirrored: NotchSettings.shared[.mirroredPreview])
                .opacity(camera.state == .running ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: camera.state)
            if camera.state == .starting { LoadingPulse() }
            Color.white.opacity(model.flash).allowsHitTesting(false)
            if let toast = model.selfieToast {
                VStack {
                    Spacer()
                    ToastLabel(toast: toast)
                        .background(Capsule().fill(Color.black.opacity(0.5)))
                        .padding(.bottom, 10)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(width: preview.width, height: preview.height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .offset(x: preview.minX - (model.geometry.size(.selfie).width - preview.width) / 2, y: preview.minY)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Subtle loading animation while the camera starts (driven by the clock,
/// so it stops costing anything the moment it disappears).
private struct LoadingPulse: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 6) {
                ForEach(0..<3) { i in
                    let phase = (sin(t * 5 - Double(i) * 0.7) + 1) / 2
                    Circle()
                        .fill(Color.white.opacity(0.25 + 0.5 * phase))
                        .frame(width: 6, height: 6)
                        .scaleEffect(0.8 + 0.3 * phase)
                }
            }
        }
    }
}

// MARK: - AirPods

private struct SpinningSymbol: View {
    let name: String
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Image(systemName: name)
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(.white)
                .rotation3DEffect(.degrees(NotchAnimation.reduceMotion ? 0 : sin(t * 2.1) * 55),
                                  axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        }
        .frame(width: 22, height: 20)
    }
}

/// Left and right content of a compact activity, each kept inside the
/// black wing beside the notch (never under the physical notch): `outer`
/// from the island's edge, 4 pt clear of the notch.
struct WingRow<Left: View, Right: View>: View {
    let geometry: IslandGeometry
    let shape: IslandShape
    var leftAlignment: Alignment = .center
    var rightAlignment: Alignment = .center
    var outer: CGFloat = 6
    @ViewBuilder let left: () -> Left
    @ViewBuilder let right: () -> Right

    var body: some View {
        let size = geometry.size(shape)
        let wing = (size.width - geometry.notch.width) / 2
        let slot = max(0, wing - outer - 4)
        HStack(spacing: 0) {
            left().frame(width: slot, height: size.height, alignment: leftAlignment)
                .padding(.leading, outer)
            Spacer(minLength: 0)
            right().frame(width: slot, height: size.height, alignment: rightAlignment)
                .padding(.trailing, outer)
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The colours iOS uses for battery levels (dark appearance).
enum AppleColors {
    static let green = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)     // #30D158
    static let red = Color(red: 255 / 255, green: 69 / 255, blue: 58 / 255)       // #FF453A
    static let yellow = Color(red: 255 / 255, green: 214 / 255, blue: 10 / 255)   // #FFD60A
    static func battery(_ level: Int?) -> Color { (level ?? 100) <= 20 ? red : green }
}

/// As on iPhone: a ring in the battery colour on a dim track of the same
/// colour; it fills from empty when it appears.
private struct BatteryRing: View {
    let level: Int?
    @StateObject private var appear = AppearFlag()
    var body: some View {
        let fraction = CGFloat(level ?? 0) / 100
        let color = AppleColors.battery(level)
        ZStack {
            Circle().stroke(color.opacity(0.25), lineWidth: 3)
            Circle().trim(from: 0, to: appear.on ? fraction : 0)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
        .frame(width: 18, height: 18)
        .onAppear { appear.start(.easeOut(duration: 0.7).delay(0.15)) }
    }
}

/// Flips to true just after the view appears, so values can animate in.
final class AppearFlag: ObservableObject {
    @Published var on = false
    func start(_ animation: Animation) {
        guard !on else { return }
        if NotchAnimation.reduceMotion { on = true; return }
        DispatchQueue.main.async { withAnimation(animation) { self.on = true } }
    }
}

/// The real AirPods (left and right bud, macOS's own product pictures)
/// turning around their vertical axis, as the iPhone shows them; the SF
/// Symbol where macOS has no picture for the model.
private struct TurningAirPods: View {
    let symbol: String
    var body: some View {
        if let buds = AirPodsArt.buds(for: symbol) {
            TimelineView(.animation(paused: NotchAnimation.reduceMotion)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: -3) {
                    Image(nsImage: buds.left).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    Image(nsImage: buds.right).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                }
                .frame(height: 19)
                .rotation3DEffect(.degrees(NotchAnimation.reduceMotion ? 0 : (t * 150).truncatingRemainder(dividingBy: 360)),
                                  axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            }
            .frame(height: 24)
        } else {
            SpinningSymbol(name: symbol)
        }
    }
}

/// Battery messages as the iPhone shows them in the Dynamic Island:
/// "Charging" in white with the level and battery in green; in Low Power
/// Mode everything yellow; a low battery everything red. The battery fills
/// to the level when the message appears.
private struct BatteryStatus: View {
    let notice: BatteryNotice
    let level: Int
    let geometry: IslandGeometry
    @StateObject private var appear = AppearFlag()

    private var title: String {
        switch notice {
        case .charging: "Charging"
        case .lowPower: "Low Power"
        case .lowBattery: "Low Battery"
        }
    }
    private var accent: Color {
        switch notice {
        case .charging(let lowPower): lowPower ? AppleColors.yellow : AppleColors.green
        case .lowPower: AppleColors.yellow
        case .lowBattery: AppleColors.red
        }
    }
    private var titleColor: Color {
        if case .charging(false) = notice { return .white }
        return accent
    }

    var body: some View {
        WingRow(geometry: geometry, shape: .status, leftAlignment: .leading, rightAlignment: .trailing, outer: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(titleColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } right: {
            HStack(spacing: 5) {
                Text("\(level)%")
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(accent)
                BatteryGlyph(level: level, color: accent, filled: appear.on)
            }
        }
        .onAppear { appear.start(.easeOut(duration: 0.8).delay(0.12)) }
    }
}

/// iOS's battery: rounded body with a dim track, the fill in the accent
/// colour, and the small terminal on the right.
private struct BatteryGlyph: View {
    let level: Int
    let color: Color
    let filled: Bool
    var body: some View {
        let fraction = CGFloat(min(100, max(0, level))) / 100
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(color.opacity(0.3))
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(color)
                    .frame(width: max(3, 25 * (filled ? fraction : 0)))
            }
            .frame(width: 25, height: 12)
            RoundedRectangle(cornerRadius: 1, style: .continuous)
                .fill(color.opacity(fraction >= 0.99 ? 1 : 0.4))
                .frame(width: 1.5, height: 4)
        }
    }
}
