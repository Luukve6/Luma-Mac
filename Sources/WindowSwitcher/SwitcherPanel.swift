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
    @Published var showsPreviews = true
    /// Shrinks cells when many windows wouldn't fit on screen otherwise.
    @Published var scale: CGFloat = 1

    /// Set by the controller.
    var onPick: (Int) -> Void = { _ in }
    var onHover: (Int) -> Void = { _ in }

    var cellSize: CGSize {
        let base = showsPreviews ? CGSize(width: 256, height: 200) : CGSize(width: 132, height: 120)
        // Title row and padding don't shrink; only the preview area does.
        return CGSize(width: (base.width * scale).rounded(), height: (base.height - 50) * scale + 50)
    }
    var thumbSize: CGSize {
        let base = showsPreviews ? CGSize(width: 240, height: 150) : CGSize(width: 72, height: 72)
        return CGSize(width: (base.width * scale).rounded(), height: (base.height * scale).rounded())
    }
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 14

    var selectedItem: SwitcherItem? { items.indices.contains(selection) ? items[selection] : nil }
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
                                    model: model, item: items[index], index: index,
                                    selected: index == model.selection,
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
    let item: SwitcherItem
    let index: Int
    let selected: Bool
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
                            .frame(width: (model.showsPreviews ? 88 : 64) * model.scale, height: (model.showsPreviews ? 88 : 64) * model.scale)
                            .opacity(item.kind == .window ? 1 : 0.6)
                    }
                }
                .frame(width: model.thumbSize.width, height: model.thumbSize.height)

                if model.showsPreviews, thumbnail != nil, let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 36, height: 36).offset(x: 6, y: 6)
                }
                badge(for: item)
            }
            HStack(spacing: 4) {
                if model.showsPreviews, let icon = item.icon {
                    Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                }
                Text(item.displayTitle)
                    .font(.system(size: 12, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: model.thumbSize.width)
        }
        .frame(width: model.cellSize.width - 12, height: model.cellSize.height - 12)
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.32) : Color.clear))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onHover { inside in if inside { model.onHover(index) } }
        .onTapGesture { model.onPick(index) }
        .help(item.appName)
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

private struct BadgeLabel: View {
    let symbol: String
    let text: String
    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.thinMaterial, in: Capsule())
            .offset(x: 0, y: 0)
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
        var scale: CGFloat = 1
        var columns = 1, rows = 1
        var cell = CGSize.zero
        while true {
            model.scale = scale
            cell = model.cellSize
            columns = WindowSwitcherPlanner.columns(
                count: count, cellWidth: cell.width + spacing, availableWidth: visible.width * 0.9 - 2 * padding + spacing)
            rows = (count + columns - 1) / columns
            let needed = CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing + 2 * padding
            if needed <= maxHeight || scale <= 0.55 { break }
            scale -= 0.05
        }
        model.columns = columns
        let width = CGFloat(columns) * cell.width + CGFloat(columns - 1) * spacing + 2 * padding
        let height = min(CGFloat(rows) * cell.height + CGFloat(rows - 1) * spacing + 2 * padding, maxHeight)
        let frame = NSRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(),
                           width: width, height: height)
        setFrame(frame, display: true)
    }
}
