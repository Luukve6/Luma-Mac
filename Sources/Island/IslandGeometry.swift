//
//  IslandGeometry.swift
//  MacShift
//
//  Pure sizes for the notch island's states, derived from the notch.
//

import CoreGraphics

enum IslandShape: Equatable { case collapsed, music, musicExpanded, airpods, unlock }

struct IslandGeometry: Equatable {
    /// The notch (or virtual notch) in global AppKit coordinates.
    let notch: CGRect
    let screenTop: CGFloat

    static let margin: CGFloat = 24
    /// Open player, measured from Alcove on a 13" MacBook Air (pt).
    static let expandedWidth: CGFloat = 345
    static let expandedContentHeight: CGFloat = 175

    var h: CGFloat { notch.height }

    func size(_ shape: IslandShape) -> CGSize {
        switch shape {
        case .collapsed: return notch.size
        case .music: return CGSize(width: notch.width + 2 * (h + 6), height: h)
        case .airpods: return CGSize(width: notch.width + 2 * (h + 34), height: h)
        case .unlock: return CGSize(width: notch.width + 2 * (h + 2), height: h)
        case .musicExpanded:
            return CGSize(width: max(Self.expandedWidth, notch.width + 120),
                          height: max(Self.expandedContentHeight, h + 143))
        }
    }

    func radius(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return min(10, h / 3)
        case .musicExpanded: return 36
        default: return min(14, h / 2)
        }
    }

    func ear(_ shape: IslandShape) -> CGFloat {
        switch shape {
        case .collapsed: return 4
        case .musicExpanded: return 16
        default: return 8
        }
    }

    /// The island's outline (ears included) in global coordinates.
    func islandRect(_ shape: IslandShape) -> CGRect {
        let s = size(shape), e = ear(shape)
        let width = s.width + 2 * e
        return CGRect(x: notch.midX - width / 2, y: screenTop - s.height, width: width, height: s.height)
    }

    /// Panel big enough for every state plus spring overshoot.
    var maxFrame: CGRect { frame(around: .musicExpanded, margin: Self.margin) }

    /// Panel tightly around one state (so clicks next to it go elsewhere).
    func tightFrame(_ shape: IslandShape) -> CGRect { frame(around: shape, margin: 0) }

    private func frame(around shape: IslandShape, margin: CGFloat) -> CGRect {
        let r = islandRect(shape)
        let width = (r.width + 2 * margin).rounded(.up)
        let height = (r.height + margin).rounded(.up)
        return CGRect(x: (notch.midX - width / 2).rounded(), y: screenTop - height, width: width, height: height)
    }
}
