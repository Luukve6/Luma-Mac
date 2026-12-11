//
//  IslandGeometry.swift
//  MacShift
//
//  Pure sizes for the notch island's states, derived from the notch.
//

import CoreGraphics

enum IslandShape: Equatable { case collapsed, music, musicExpanded, musicVolume, airpods, unlock }

struct IslandGeometry: Equatable {
    /// The notch (or virtual notch) in global AppKit coordinates.
    let notch: CGRect
    let screenTop: CGFloat

    static let margin: CGFloat = 24
    /// Open player, measured from Alcove on a 13" MacBook Air (pt).
    static let expandedWidth: CGFloat = 345
    static let expandedContentHeight: CGFloat = 175
    /// Extra height for the volume row under the controls.
    static let volumeRowHeight: CGFloat = 32

    var h: CGFloat { notch.height }

    func size(_ shape: IslandShape) -> CGSize {
        switch shape {
        case .collapsed: return notch.size
        // Measured from Alcove: 253 × 33 pt around a 179 × 32 notch.
        case .music: return CGSize(width: notch.width + 74, height: h + 1)
        case .airpods: return CGSize(width: notch.width + 74, height: h + 1)   // as Alcove: same as music
        case .unlock: return CGSize(width: notch.width + 74, height: h + 1)
        case .musicExpanded:
            return CGSize(width: max(Self.expandedWidth, notch.width + 120),
                          height: max(Self.expandedContentHeight, h + 143))
        case .musicVolume:
            let s = size(.musicExpanded)
            return CGSize(width: s.width, height: s.height + Self.volumeRowHeight)
        }
    }

    func radius(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return min(10, h / 3)
        case .musicExpanded, .musicVolume: return 36
        case .music, .airpods, .unlock: return 12
        }
    }

    func ear(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return 4
        case .musicExpanded, .musicVolume: return 16
        case .music, .airpods, .unlock: return 6
        }
    }

    /// The island's outline (ears included) in global coordinates.
    func islandRect(_ shape: IslandShape) -> CGRect {
        let s = size(shape), e = ear(shape)
        let width = s.width + 2 * e
        return CGRect(x: notch.midX - width / 2, y: screenTop - s.height, width: width, height: s.height)
    }

    /// Panel big enough for every state plus spring overshoot.
    var maxFrame: CGRect { frame(around: .musicVolume, margin: Self.margin) }

    /// Panel tightly around one state (so clicks next to it go elsewhere).
    func tightFrame(_ shape: IslandShape) -> CGRect { frame(around: shape, margin: 0) }

    private func frame(around shape: IslandShape, margin: CGFloat) -> CGRect {
        let r = islandRect(shape)
        let width = (r.width + 2 * margin).rounded(.up)
        let height = (r.height + margin).rounded(.up)
        return CGRect(x: (notch.midX - width / 2).rounded(), y: screenTop - height, width: width, height: height)
    }
}
