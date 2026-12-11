//
//  NotchMirrorPanel.swift
//  MacShift
//
//  The island: a black notch-shaped surface that starts exactly on the
//  physical notch, springs wider, then taller, and shows the camera inside.
//  Drawn in a borderless, transparent, non-activating panel whose top edge is
//  the screen's top edge, so the island and the notch are one shape.
//

import AppKit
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

/// Everything the island view animates.
final class NotchMirrorModel: ObservableObject {
    @Published var layout: NotchLayout
    @Published var size: CGSize
    @Published var bottomRadius: CGFloat
    @Published var ear: CGFloat
    @Published var contentOpacity: Double = 0
    @Published var mirrored = true
    /// False while closed: the view then draws nothing (no camera view, no
    /// loading animation), so a hidden panel costs nothing.
    @Published var isActive = false
    /// Shutter flash (0…1) and the confirmation shown after a photo.
    @Published var flash: Double = 0
    @Published var toast: String?
    private var toastGeneration = 0

    func showToast(_ text: String) {
        toastGeneration += 1
        let generation = toastGeneration
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.toastGeneration == generation else { return }
            withAnimation(.easeIn(duration: 0.25)) { self.toast = nil }
        }
    }

    var onBackgroundClick: () -> Void = {}

    init(layout: NotchLayout) {
        self.layout = layout
        size = layout.collapsedSize
        bottomRadius = layout.collapsedBottomRadius
        ear = NotchLayout.earCollapsed
    }

    func collapse() {
        size = layout.collapsedSize
        bottomRadius = layout.collapsedBottomRadius
        ear = NotchLayout.earCollapsed
        contentOpacity = 0
    }
}

struct NotchMirrorView: View {
    @ObservedObject var model: NotchMirrorModel
    @ObservedObject var camera: CameraMirror

    var body: some View {
        let layout = model.layout
        ZStack(alignment: .top) {
            // Clicks on the transparent area around the island close it.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.onBackgroundClick() }

            ZStack(alignment: .top) {
                NotchShape(bottomRadius: model.bottomRadius, ear: model.ear)
                    .fill(Color.black)
                    .frame(width: model.size.width + 2 * model.ear, height: model.size.height)

                if model.isActive {
                    content(layout)
                        .frame(width: layout.cameraSize.width, height: layout.cameraSize.height)
                    .clipShape(RoundedRectangle(cornerRadius: layout.cameraCornerRadius, style: .continuous))
                    .padding(.top, layout.notch.height + NotchLayout.gap)
                    .opacity(model.contentOpacity)
                    .scaleEffect(0.86 + 0.14 * model.contentOpacity, anchor: .top)
                        .blur(radius: (1 - model.contentOpacity) * 8)
                }
            }
            // The island is clipped to its own shape while it grows, so the
            // camera never shows outside the black surface.
            .mask(alignment: .top) {
                NotchShape(bottomRadius: model.bottomRadius, ear: model.ear)
                    .frame(width: model.size.width + 2 * model.ear, height: model.size.height)
            }
            .contentShape(NotchShape(bottomRadius: model.bottomRadius, ear: model.ear))
            .onTapGesture {}   // clicks on the island itself do nothing
        }
        .frame(width: layout.panelFrame.width, height: layout.panelFrame.height, alignment: .top)
    }

    @ViewBuilder private func content(_ layout: NotchLayout) -> some View {
        ZStack {
            Color(white: 0.06)
            CameraPreview(session: camera.session, mirrored: model.mirrored)
                .opacity(camera.state == .running ? 1 : 0)
                .animation(.easeOut(duration: 0.25), value: camera.state)
            switch camera.state {
            case .starting:
                LoadingPulse()
            case .idle:
                EmptyView()
            case .denied:
                Button {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                        NSWorkspace.shared.open(url)
                    }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "video.slash").font(.system(size: 22))
                        Text("Allow camera access").font(.system(size: 11))
                    }
                    .foregroundStyle(.white.opacity(0.7))
                }
                .buttonStyle(.plain)
            case .unavailable:
                Image(systemName: "video.slash").font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))
            case .running:
                EmptyView()
            }
            Color.white.opacity(model.flash).allowsHitTesting(false)
            if let toast = model.toast {
                VStack {
                    Spacer()
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.6)))
                        .padding(.bottom, 10)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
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

/// MacShift is never the active app: take clicks on the first click.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchMirrorPanel: NSPanel {
    init(model: NotchMirrorModel, camera: CameraMirror) {
        super.init(contentRect: model.layout.panelFrame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        // Alcove draws its island one level below the cursor level and keeps
        // itself in front within that level (measured: a window at the same
        // level stays behind it). Notch Mirror uses the highest window level
        // there is, so it covers Alcove while open. The pointer is drawn by
        // the display hardware and stays visible on top.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.maximumWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        let host = FirstClickHostingView(rootView: NotchMirrorView(model: model, camera: camera))
        host.frame = NSRect(origin: .zero, size: model.layout.panelFrame.size)
        host.autoresizingMask = [.width, .height]
        contentView = host
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Borderless windows may cover the menu bar: keep the frame as given.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
