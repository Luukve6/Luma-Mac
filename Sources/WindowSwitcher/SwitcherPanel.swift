//
//  SwitcherPanel.swift
//  MacShift
//
//  The switcher's on-screen part: a non-activating HUD panel (it never takes
//  focus from the app you're in) with a SwiftUI grid of window previews.
//  Created on first use, emptied when it closes.
//

import AppKit
import SwiftUI

final class SwitcherModel: ObservableObject {
    @Published var items: [SwitcherItem] = []
    @Published var thumbnails: [CGWindowID: CGImage] = [:]
    @Published var selection = 0
    @Published var columns = 1
    /// One size for every cell; set once per layout, never per cell.
    @Published var metrics = SwitcherMetrics(previews: true, scale: 1)

    /// Set by the controller.
    var onPick: (Int) -> Void = { _ in }
    var onHover: (Int) -> Void = { _ in }
    var onAction: (Int, SwitcherCommand) -> Void = { _, _ in }
    /// The cell under the pointer; it shows the close/minimize buttons.
    @Published var hovered: Int?

    static let spacing: CGFloat = 6
    static let padding: CGFloat = 14

    var selectedItem: SwitcherItem? { items.indices.contains(selection) ? items[selection] : nil }
}

/// Sizes shared by every cell. Passed to cells by value, so all cells
/// always use the same size, whichever cell is redrawn.
struct SwitcherMetrics: Equatable {
    let previews: Bool
    let scale: CGFloat

    /// Thumbnail area; the title row and padding don't shrink.
    var thumbSize: CGSize {
        let base = previews ? CGSize(width: 240, height: 150) : CGSize(width: 116, height: 72)
        return CGSize(width: (base.width * scale).rounded(), height: (base.height * scale).rounded())
    }
    var cellSize: CGSize { CGSize(width: thumbSize.width + 16, height: thumbSize.height + 50) }
    var iconSize: CGFloat { ((previews ? 88 : 64) * scale).rounded() }
}

private struct SwitcherGrid: View {
    @ObservedObject var model: SwitcherModel

    var body: some View {
        // Cells get value copies of their item: when the list is emptied on
        // close, no cell is left looking up an index that no longer exists.
        let items = model.items
        let columns = max(1, model.columns)
        let rows = stride(from: 0, to: items.count, by: columns).map { start in
            Array(start..<min(start + columns, items.count))
        }
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: SwitcherModel.spacing) {
                    ForEach(rows, id: \.first) { row in
                        HStack(spacing: SwitcherModel.spacing) {
                            ForEach(row, id: \.self) { index in
                                SwitcherCell(
                                    model: model, metrics: model.metrics, item: items[index], index: index,
                                    selected: index == model.selection,
                                    hovered: index == model.hovered,
                                    thumbnail: items[index].windowID.flatMap { model.thumbnails[$0] })
                                    .id(index)
                            }
                        }
                    }
                }
                .padding(SwitcherModel.padding)
            }
            .onChange(of: model.selection) { _, new in
                proxy.scrollTo(new)
            }
        }
    }
}

private struct SwitcherCell: View {
    let model: SwitcherModel
    let metrics: SwitcherMetrics
    let item: SwitcherItem
    let index: Int
    let selected: Bool
    let hovered: Bool
    let thumbnail: CGImage?

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Group {
                    if let thumbnail {
                        Image(decorative: thumbnail, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    } else if let icon = item.icon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: metrics.iconSize, height: metrics.iconSize)
                            .opacity(item.kind == .window ? 1 : 0.6)
                    }
                }
                .frame(width: metrics.thumbSize.width, height: metrics.thumbSize.height)

                if metrics.previews, thumbnail != nil, let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 36, height: 36).offset(x: 6, y: 6)
                }
            }
            .overlay(alignment: .bottom) { badge(for: item).padding(.bottom, 2) }
            .overlay(alignment: .topLeading) {
                if hovered { closeButton.offset(x: -3, y: -3) }
            }
            HStack(spacing: 4) {
                if metrics.previews, let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(item.displayTitle)
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: metrics.thumbSize.width)
        }
        .frame(width: metrics.cellSize.width - 12, height: metrics.cellSize.height - 12)
        .padding(6)
        // Selection = a blue border only; nothing else about the cell changes.
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .systemBlue), lineWidth: 3)
                .opacity(selected ? 1 : 0))
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                model.onHover(index)
                if model.hovered != index { model.hovered = index }
            } else if model.hovered == index {
                model.hovered = nil
            }
        }
        .onTapGesture { model.onPick(index) }
        .help(item.appName)
    }

    /// Red close button, shown while the pointer is on the cell. For an
    /// app without windows it quits the app.
    private var closeButton: some View {
        CellButton(symbol: "xmark", color: .systemRed,
                   help: item.isWindowless ? "Quit \(item.appName)" : "Close Window") {
            model.onAction(index, item.isWindowless ? .quitApp : .closeWindow)
        }
    }

    @ViewBuilder private func badge(for item: SwitcherItem) -> some View {
        switch item.kind {
        case .minimized: BadgeLabel(symbol: "minus", text: "Minimized")
        case .hiddenApp: BadgeLabel(symbol: "eye.slash", text: "Hidden")
        case .appWithoutWindows: BadgeLabel(symbol: "macwindow", text: "No windows")
        case .window: EmptyView()
        }
    }
}

private struct CellButton: View {
    let symbol: String
    let color: NSColor
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 7, weight: .heavy))
                .foregroundStyle(Color.black.opacity(0.6))
                .frame(width: 14, height: 14)
                .background(Circle().fill(Color(nsColor: color)))
                .overlay(Circle().strokeBorder(Color.black.opacity(0.2), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct BadgeLabel: View {
    let symbol: String
    let text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.thinMaterial, in: Capsule())
    }
}

/// Clicks land on the first click even though MacShift is never active.
private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class SwitcherPanel: NSPanel {
    let model = SwitcherModel()

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 400, height: 240),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false

        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = 18
        blur.layer?.masksToBounds = true
        let host = FirstMouseHostingView(rootView: SwitcherGrid(model: model))
        host.translatesAutoresizingMaskIntoConstraints = false
        blur.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: blur.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: blur.trailingAnchor),
            host.topAnchor.constraint(equalTo: blur.topAnchor),
            host.bottomAnchor.constraint(equalTo: blur.bottomAnchor),
        ])
        contentView = blur
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Sizes the grid for the current items and centers it on `screen`.
    func layout(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let spacing = SwitcherModel.spacing, padding = SwitcherModel.padding
        let count = max(1, model.items.count)
        let maxHeight = visible.height * 0.85
        // Largest scale (down to 55%) at which every window fits without
        // scrolling; past that the grid scrolls.
        let previews = model.metrics.previews
        var scale: CGFloat = 1
        var columns = 1, rows = 1
        var cell = CGSize.zero
        while true {
            cell = SwitcherMetrics(previews: previews, scale: scale).cellSize
            columns = WindowSwitcherPlanner.columns(
                count: count, cellWidth: cell.width + spacing, availableWidth: visible.width * 0.9 - 2 * padding + spacing)
            rows = (count + columns - 1) / columns
            let needed = CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing + 2 * padding
            if needed <= maxHeight || scale <= 0.55 { break }
            scale -= 0.05
        }
        let metrics = SwitcherMetrics(previews: previews, scale: scale)
        if metrics != model.metrics { model.metrics = metrics }
        if columns != model.columns { model.columns = columns }
        let width = CGFloat(columns) * cell.width + CGFloat(columns - 1) * spacing + 2 * padding
        let height = min(CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing + 2 * padding, maxHeight)
        let frame = NSRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(),
                           width: width, height: height)
        setFrame(frame, display: true)
    }
}
