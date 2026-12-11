//
//  NotchActivity.swift
//  Luma
//
//  What the notch can show, and the one place that decides which of the
//  things that are going on wins. Pure, so the priority rules are tested.
//

import CoreGraphics

struct AirPodsInfo: Equatable {
    var name: String
    var symbol: String
    /// Lowest of the buds (or the single level for AirPods Max / Beats).
    var battery: Int?
    var caseBattery: Int?
}

struct NotchToast: Equatable {
    var symbol: String
    var text: String
}

enum HUDKind: Equatable { case volume, brightness }

/// Battery messages as the iPhone shows them in the Dynamic Island.
enum BatteryNotice: Equatable {
    case charging(lowPower: Bool)
    case lowPower
    case lowBattery
}

enum NotchActivity: Equatable {
    case idle
    case music
    case musicExpanded(volumeRow: Bool)
    case selfie
    case locked
    case unlocking
    case airpods(AirPodsInfo)
    case battery(BatteryNotice, level: Int)
    case hud(HUDKind)
    case toast(NotchToast)

    /// Identity of the content: changing it cross-fades the content, while
    /// changes within one kind (the volume row, a new level) animate in place.
    var contentKind: String {
        switch self {
        case .idle: "idle"
        case .music: "music"
        case .musicExpanded: "player"
        case .selfie: "selfie"
        case .locked, .unlocking: "lock"
        case .airpods: "airpods"
        case .battery: "battery"
        case .hud: "hud"
        case .toast: "toast"
        }
    }

    func shape(_ style: CompactStyle) -> IslandShape {
        switch self {
        case .idle: .collapsed
        case .music: style == .under ? .musicUnder : .music
        case .musicExpanded(let row): row ? .musicVolume : .musicExpanded
        case .selfie: .selfie
        case .locked, .unlocking: .compact
        case .airpods: .pods
        case .battery: .status
        case .hud: .hud
        case .toast: .toast
        }
    }

    var isPlayer: Bool { if case .musicExpanded = self { return true } else { return false } }
}

/// Everything that is going on; `resolved` picks what the notch shows.
/// Temporary activities (HUDs, toasts, AirPods, charging, unlock) sit on
/// top of the lasting ones and never remove them, so the notch returns to
/// the right state on its own when they end.
struct ActivityState: Equatable {
    var locked = false
    var unlocking = false
    var hud: HUDKind?
    var toast: NotchToast?
    var transient: NotchActivity?     // AirPods or a battery message
    var selfieOpen = false
    var playerOpen = false
    var volumeRow = false
    var hasMedia = false              // a song is playing, or paused just now

    var resolved: NotchActivity {
        if locked { return .locked }
        if let hud { return .hud(hud) }
        if let toast { return .toast(toast) }
        if unlocking { return .unlocking }
        if selfieOpen { return .selfie }
        if let transient { return transient }
        if playerOpen { return .musicExpanded(volumeRow: volumeRow) }
        if hasMedia { return .music }
        return .idle
    }
}
