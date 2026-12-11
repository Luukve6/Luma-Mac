//
//  NotchSettings.swift
//  Luma
//
//  Every tunable of the notch: sizes (in points, so they scale on Retina),
//  animation speeds, behaviour and sound effects. Defaults are the measured
//  Alcove sizes and the tuned springs, so nothing needs adjusting. Each
//  value has a range that keeps the layout intact, and is stored in the
//  app's UserDefaults under "notch.<name>".
//

import Combine
import Foundation

final class NotchSettings: ObservableObject {
    static let shared = NotchSettings()

    struct Range { let min: Double; let max: Double; let step: Double; let defaultValue: Double }

    enum Key: String, CaseIterable {
        // Appearance
        case compactWing, compactHeightExtra, expandedWidth, expandedHeight, cornerRadius
        case contentPadding, artworkSize, iconSize, hudWing
        // Selfie
        case selfieWidth, selfieHeight, selfiePreviewInset
        // Animations
        case openSpeed, closeSpeed, transitionSpeed, springIntensity, hoverSpeed
        case hoverOpenDelay, hoverCloseDelay, hudDuration
        // Sounds
        case soundVolume

        var range: Range {
            switch self {
            case .compactWing: Range(min: 24, max: 60, step: 1, defaultValue: 37)
            case .compactHeightExtra: Range(min: 0, max: 8, step: 0.5, defaultValue: 1)
            case .expandedWidth: Range(min: 320, max: 440, step: 1, defaultValue: 345)
            case .expandedHeight: Range(min: 160, max: 230, step: 1, defaultValue: 175)
            case .cornerRadius: Range(min: 16, max: 44, step: 1, defaultValue: 36)
            case .contentPadding: Range(min: 12, max: 28, step: 0.5, defaultValue: 18)
            case .artworkSize: Range(min: 44, max: 68, step: 1, defaultValue: 56)
            case .iconSize: Range(min: 14, max: 24, step: 1, defaultValue: 20)
            case .hudWing: Range(min: 44, max: 90, step: 1, defaultValue: 58)
            case .selfieWidth: Range(min: 240, max: 520, step: 2, defaultValue: 336)
            case .selfieHeight: Range(min: 180, max: 420, step: 2, defaultValue: 282)
            case .selfiePreviewInset: Range(min: 4, max: 16, step: 1, defaultValue: 8)
            case .openSpeed: Range(min: 0.5, max: 2, step: 0.05, defaultValue: 1)
            case .closeSpeed: Range(min: 0.5, max: 2, step: 0.05, defaultValue: 1)
            case .transitionSpeed: Range(min: 0.5, max: 2, step: 0.05, defaultValue: 1)
            case .springIntensity: Range(min: 0, max: 1, step: 0.05, defaultValue: 0.35)
            case .hoverSpeed: Range(min: 0.5, max: 2, step: 0.05, defaultValue: 1)
            case .hoverOpenDelay: Range(min: 0, max: 1, step: 0.02, defaultValue: 0.12)
            case .hoverCloseDelay: Range(min: 0.1, max: 2, step: 0.05, defaultValue: 0.35)
            case .hudDuration: Range(min: 0.6, max: 5, step: 0.1, defaultValue: 1.6)
            case .soundVolume: Range(min: 0, max: 1, step: 0.05, defaultValue: 0.6)
            }
        }
    }

    enum Toggle: String, CaseIterable {
        case openOnHover, closeOnLeave, showVolumeHUD, showBrightnessHUD, showOnLockScreen
        case mirroredPreview, photoFeedback, showCharging
        case sounds, soundLock, soundUnlock, soundPhoto, soundVolumeFeedback

        var defaultValue: Bool { true }
    }

    enum Category: CaseIterable { case appearance, selfie, animations, behavior }

    static func keys(in category: Category) -> [Key] {
        switch category {
        case .appearance: [.compactWing, .compactHeightExtra, .expandedWidth, .expandedHeight, .cornerRadius,
                           .contentPadding, .artworkSize, .iconSize, .hudWing]
        case .selfie: [.selfieWidth, .selfieHeight, .selfiePreviewInset]
        case .animations: [.openSpeed, .closeSpeed, .transitionSpeed, .springIntensity, .hoverSpeed,
                           .hoverOpenDelay, .hoverCloseDelay, .hudDuration]
        case .behavior: [.soundVolume]
        }
    }

    static func toggles(in category: Category) -> [Toggle] {
        switch category {
        case .appearance: []
        case .selfie: [.mirroredPreview, .photoFeedback]
        case .animations: []
        case .behavior: [.openOnHover, .closeOnLeave, .showVolumeHUD, .showBrightnessHUD, .showOnLockScreen,
                         .showCharging, .sounds, .soundLock, .soundUnlock, .soundPhoto, .soundVolumeFeedback]
        }
    }

    @Published private var values: [Key: Double] = [:]
    @Published private var flags: [Toggle: Bool] = [:]
    private let defaults = UserDefaults.standard

    private init() {
        for key in Key.allCases {
            let stored = defaults.object(forKey: "notch." + key.rawValue) as? Double
            values[key] = Self.clamp(stored ?? key.range.defaultValue, key.range)
        }
        for toggle in Toggle.allCases {
            flags[toggle] = defaults.object(forKey: "notch." + toggle.rawValue) as? Bool ?? toggle.defaultValue
        }
        // Mirror orientation predates this store.
        if defaults.object(forKey: "notch.mirroredPreview") == nil, defaults.object(forKey: "notchMirrorMirrored") != nil {
            flags[.mirroredPreview] = defaults.bool(forKey: "notchMirrorMirrored")
        }
    }

    subscript(key: Key) -> Double {
        get { values[key] ?? key.range.defaultValue }
        set {
            let v = Self.clamp(newValue, key.range)
            guard values[key] != v else { return }
            values[key] = v
            defaults.set(v, forKey: "notch." + key.rawValue)
        }
    }

    subscript(toggle: Toggle) -> Bool {
        get { flags[toggle] ?? toggle.defaultValue }
        set {
            guard flags[toggle] != newValue else { return }
            flags[toggle] = newValue
            defaults.set(newValue, forKey: "notch." + toggle.rawValue)
        }
    }

    func reset(_ category: Category) {
        for key in Self.keys(in: category) { self[key] = key.range.defaultValue }
        for toggle in Self.toggles(in: category) { self[toggle] = toggle.defaultValue }
    }

    func resetAll() { Category.allCases.forEach(reset) }

    var metrics: NotchMetrics {
        NotchMetrics(compactWing: self[.compactWing], compactHeightExtra: self[.compactHeightExtra],
                     expandedWidth: self[.expandedWidth], expandedHeight: self[.expandedHeight],
                     cornerRadius: self[.cornerRadius], contentPadding: self[.contentPadding],
                     artworkSize: self[.artworkSize], iconSize: self[.iconSize], hudWing: self[.hudWing],
                     selfieWidth: self[.selfieWidth], selfieHeight: self[.selfieHeight],
                     selfieInset: self[.selfiePreviewInset])
    }

    private static func clamp(_ value: Double, _ range: Range) -> Double { min(range.max, max(range.min, value)) }
}
