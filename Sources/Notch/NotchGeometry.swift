//
//  NotchGeometry.swift
//  Luma
//
//  Pure sizes for every notch state, derived from the notch and the user's
//  metrics (points). The physical notch is the anchor: every shape is
//  centred on it and hangs from the screen's top edge.
//

import CoreGraphics

/// User-tunable sizes (see NotchSettings for ranges and defaults).
struct NotchMetrics: Equatable {
    var compactWing: CGFloat = 37
    var compactHeightExtra: CGFloat = 1
    var expandedWidth: CGFloat = 345
    var expandedHeight: CGFloat = 175
    var cornerRadius: CGFloat = 36
    var contentPadding: CGFloat = 18
    var artworkSize: CGFloat = 56
    var iconSize: CGFloat = 20
    var hudWing: CGFloat = 48
    var selfieWidth: CGFloat = 336
    var selfieHeight: CGFloat = 282
    var selfieInset: CGFloat = 8

    static let volumeRowHeight: CGFloat = 32
}

enum IslandShape: Equatable, CaseIterable {
    case collapsed
    case music          // cover and waveform beside the notch
    case musicUnder     // no room beside the notch: a strip under it
    case musicExpanded
    case musicVolume
    case selfie
    case hud            // volume / brightness
    case compact        // lock, AirPods: activity beside the notch
    case status         // battery: "Charging" … 86 % as on iPhone
    case pods           // AirPods: the turning pair and the ring
    case toast
}

/// How the music activity fits beside the notch, from the room the menu
/// bar leaves.
enum CompactStyle: Equatable { case full, waveOnly, under }

struct IslandGeometry: Equatable {
    /// The notch (or virtual notch) in global AppKit coordinates.
    let notch: CGRect
    let screenTop: CGFloat
    var metrics = NotchMetrics()
    /// Free room on the tighter side of the notch (nil: not measured).
    var availableWing: CGFloat?

    static let margin: CGFloat = 24

    var h: CGFloat { notch.height }

    /// The wing the music activity uses on each side of the notch.
    var musicWing: CGFloat { min(metrics.compactWing, availableWing ?? .infinity) }

    var compactStyle: CompactStyle {
        let wing = musicWing
        if wing >= 30 { return .full }
        if wing >= 16 { return .waveOnly }
        return .under
    }

    func size(_ shape: IslandShape) -> CGSize {
        let compactHeight = h + metrics.compactHeightExtra
        switch shape {
        case .collapsed: return notch.size
        case .music: return CGSize(width: notch.width + 2 * musicWing.rounded(), height: compactHeight)
        case .musicUnder: return CGSize(width: notch.width, height: h + 16)
        case .compact: return CGSize(width: notch.width + 2 * metrics.compactWing, height: compactHeight)
        case .hud: return CGSize(width: notch.width + 2 * metrics.hudWing, height: compactHeight)
        case .status: return CGSize(width: notch.width + 2 * (metrics.hudWing + 34), height: compactHeight)
        case .pods: return CGSize(width: notch.width + 2 * (metrics.compactWing + 20), height: compactHeight)
        case .musicExpanded:
            return CGSize(width: max(metrics.expandedWidth, notch.width + 120),
                          height: max(metrics.expandedHeight, h + 143))
        case .musicVolume:
            let s = size(.musicExpanded)
            return CGSize(width: s.width, height: s.height + NotchMetrics.volumeRowHeight)
        case .selfie:
            return CGSize(width: max(metrics.selfieWidth, notch.width + 24), height: max(metrics.selfieHeight, h + 120))
        case .toast:
            return CGSize(width: max(notch.width + 140, 300), height: h + 30)
        }
    }

    func radius(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return min(10, h / 3)
        case .musicExpanded, .musicVolume: return metrics.cornerRadius
        case .selfie: return metrics.selfieInset + 18
        case .music, .compact, .hud, .status, .pods: return 12
        case .musicUnder, .toast: return 14
        }
    }

    func ear(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return 4
        case .musicExpanded, .musicVolume: return 16
        case .selfie: return 12
        case .music, .compact, .hud, .status, .pods, .musicUnder: return 6
        case .toast: return 8
        }
    }

    /// Camera view inside the selfie island: under the notch band, inset.
    var selfiePreview: CGRect {
        let s = size(.selfie), inset = metrics.selfieInset
        return CGRect(x: inset, y: h + 2, width: s.width - 2 * inset, height: s.height - h - 2 - inset)
    }

    /// The island's outline (ears included) in global coordinates.
    func islandRect(_ shape: IslandShape) -> CGRect {
        let s = size(shape), e = ear(shape)
        let width = s.width + 2 * e
        return CGRect(x: notch.midX - width / 2, y: screenTop - s.height, width: width, height: s.height)
    }

    /// Panel big enough for both shapes of a transition plus spring
    /// overshoot. Centred exactly on the notch so resizing never shifts
    /// the content by a fraction of a point.
    func frame(around shapes: [IslandShape], margin: CGFloat = IslandGeometry.margin) -> CGRect {
        var width: CGFloat = 0, height: CGFloat = 0
        for shape in shapes {
            let r = islandRect(shape)
            width = max(width, r.width + 2 * margin)
            height = max(height, r.height + margin)
        }
        let x = (notch.midX - width / 2).rounded(.down)
        width = 2 * (notch.midX - x)
        height = height.rounded(.up)
        return CGRect(x: x, y: screenTop - height, width: width, height: height)
    }

    /// Every shape at once (for a transition interrupted halfway).
    var maxFrame: CGRect { frame(around: IslandShape.allCases) }

    /// Panel tightly around one state, so clicks next to it go elsewhere.
    func tightFrame(_ shape: IslandShape) -> CGRect { frame(around: [shape], margin: 0) }
}
