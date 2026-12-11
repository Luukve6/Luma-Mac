//
//  SettingsStore.swift
//  MacShift
//
//  The single source of truth for user settings. Values are persisted in
//  UserDefaults (nl.macshift.app) the moment they change, and every change
//  is announced through `onChange` so the TweakManager can reconcile.
//

import Foundation
import Combine

enum DockClickAction: String, CaseIterable, Identifiable {
    case minimizeWindow   // Windows taskbar style: minimize the active window
    case hideApp          // WinDock's original default: ⌘H the whole app

    var id: String { rawValue }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    enum Key: String, CaseIterable {
        case pauseAll
        case showMenuBarIcon
        case dockClickToMinimize
        case dockRestoreOnClick
        case dockClickAction
        case maximizeEnabled
        case maximizeSecondClick
        case maximizeOptionForFullscreen
        case maximizeAnimate
        case switcherRestoreEnabled
        case switcherOnlyWhenNoVisibleWindows
        case windowSwitcherEnabled
        case windowSwitcherShortcut
        case windowSwitcherShowPreviews
        case windowSwitcherIncludeMinimized
        case windowSwitcherIncludeAppsWithoutWindows
        case islandMusic
        case islandAirPods
        case islandUnlock
        case islandArtwork
        case islandAlwaysNotch
        case notchMirrorEnabled
        case notchMirrorShowIcon
        case notchMirrorMirrored
        case notchMirrorSize
        case notchMirrorSpeed
        case notchMirrorHotKeyCode
        case notchMirrorHotKeyModifiers
        case notchMirrorHotKeyLabel
        case hasCompletedFirstLaunch
    }

    private let defaults: UserDefaults

    /// Called after any persisted value changes.
    var onChange: (() -> Void)?

    @Published var pauseAll: Bool { didSet { store(.pauseAll, pauseAll) } }
    @Published var showMenuBarIcon: Bool { didSet { store(.showMenuBarIcon, showMenuBarIcon) } }

    @Published var dockClickToMinimize: Bool { didSet { store(.dockClickToMinimize, dockClickToMinimize) } }
    @Published var dockRestoreOnClick: Bool { didSet { store(.dockRestoreOnClick, dockRestoreOnClick) } }
    @Published var dockClickAction: DockClickAction { didSet { store(.dockClickAction, dockClickAction.rawValue) } }

    @Published var maximizeEnabled: Bool { didSet { store(.maximizeEnabled, maximizeEnabled) } }
    @Published var maximizeSecondClick: MaximizeSecondClick { didSet { store(.maximizeSecondClick, maximizeSecondClick.rawValue) } }
    @Published var maximizeOptionForFullscreen: Bool { didSet { store(.maximizeOptionForFullscreen, maximizeOptionForFullscreen) } }
    @Published var maximizeAnimate: Bool { didSet { store(.maximizeAnimate, maximizeAnimate) } }

    @Published var switcherRestoreEnabled: Bool { didSet { store(.switcherRestoreEnabled, switcherRestoreEnabled) } }
    @Published var switcherOnlyWhenNoVisibleWindows: Bool { didSet { store(.switcherOnlyWhenNoVisibleWindows, switcherOnlyWhenNoVisibleWindows) } }

    @Published var windowSwitcherEnabled: Bool { didSet { store(.windowSwitcherEnabled, windowSwitcherEnabled) } }
    @Published var windowSwitcherShortcut: WindowSwitcherShortcut { didSet { store(.windowSwitcherShortcut, windowSwitcherShortcut.rawValue) } }
    @Published var windowSwitcherShowPreviews: Bool { didSet { store(.windowSwitcherShowPreviews, windowSwitcherShowPreviews) } }
    @Published var windowSwitcherIncludeMinimized: Bool { didSet { store(.windowSwitcherIncludeMinimized, windowSwitcherIncludeMinimized) } }
    @Published var windowSwitcherIncludeAppsWithoutWindows: Bool { didSet { store(.windowSwitcherIncludeAppsWithoutWindows, windowSwitcherIncludeAppsWithoutWindows) } }

    @Published var islandMusic: Bool { didSet { store(.islandMusic, islandMusic) } }
    @Published var islandAirPods: Bool { didSet { store(.islandAirPods, islandAirPods) } }
    @Published var islandUnlock: Bool { didSet { store(.islandUnlock, islandUnlock) } }
    @Published var islandArtwork: Bool { didSet { store(.islandArtwork, islandArtwork) } }
    @Published var islandAlwaysNotch: Bool { didSet { store(.islandAlwaysNotch, islandAlwaysNotch) } }
    @Published var notchMirrorEnabled: Bool { didSet { store(.notchMirrorEnabled, notchMirrorEnabled) } }
    @Published var notchMirrorShowIcon: Bool { didSet { store(.notchMirrorShowIcon, notchMirrorShowIcon) } }
    @Published var notchMirrorMirrored: Bool { didSet { store(.notchMirrorMirrored, notchMirrorMirrored) } }
    /// Camera view scale: 1.0 = 320 × 240 pt.
    @Published var notchMirrorSize: Double { didSet { store(.notchMirrorSize, notchMirrorSize) } }
    /// Animation speed multiplier: 1.0 = default, 2.0 = twice as fast.
    @Published var notchMirrorSpeed: Double { didSet { store(.notchMirrorSpeed, notchMirrorSpeed) } }
    /// Global shortcut; key code -1 = none.
    @Published var notchMirrorHotKeyCode: Int { didSet { store(.notchMirrorHotKeyCode, notchMirrorHotKeyCode) } }
    @Published var notchMirrorHotKeyModifiers: Int { didSet { store(.notchMirrorHotKeyModifiers, notchMirrorHotKeyModifiers) } }
    @Published var notchMirrorHotKeyLabel: String { didSet { store(.notchMirrorHotKeyLabel, notchMirrorHotKeyLabel) } }

    var hasCompletedFirstLaunch: Bool {
        get { defaults.bool(forKey: Key.hasCompletedFirstLaunch.rawValue) }
        set { defaults.set(newValue, forKey: Key.hasCompletedFirstLaunch.rawValue) }
    }

    static let factoryDefaults: [String: Any] = [
        Key.pauseAll.rawValue: false,
        Key.showMenuBarIcon.rawValue: true,
        Key.dockClickToMinimize.rawValue: true,
        Key.dockRestoreOnClick.rawValue: true,
        Key.dockClickAction.rawValue: DockClickAction.minimizeWindow.rawValue,
        Key.maximizeEnabled.rawValue: true,
        Key.maximizeSecondClick.rawValue: MaximizeSecondClick.fullscreen.rawValue,
        Key.maximizeOptionForFullscreen.rawValue: true,
        Key.maximizeAnimate.rawValue: true,
        Key.switcherRestoreEnabled.rawValue: true,
        Key.switcherOnlyWhenNoVisibleWindows.rawValue: true,
        Key.windowSwitcherEnabled.rawValue: false,
        Key.windowSwitcherShortcut.rawValue: WindowSwitcherShortcut.commandTab.rawValue,
        Key.windowSwitcherShowPreviews.rawValue: true,
        Key.windowSwitcherIncludeMinimized.rawValue: true,
        Key.windowSwitcherIncludeAppsWithoutWindows.rawValue: true,
        Key.islandMusic.rawValue: true,
        Key.islandAirPods.rawValue: true,
        Key.islandUnlock.rawValue: true,
        Key.islandArtwork.rawValue: true,
        Key.islandAlwaysNotch.rawValue: true,
        Key.notchMirrorEnabled.rawValue: true,
        Key.notchMirrorShowIcon.rawValue: true,
        Key.notchMirrorMirrored.rawValue: true,
        Key.notchMirrorSize.rawValue: 1.0,
        Key.notchMirrorSpeed.rawValue: 1.0,
        Key.notchMirrorHotKeyCode.rawValue: -1,
        Key.notchMirrorHotKeyModifiers.rawValue: 0,
        Key.notchMirrorHotKeyLabel.rawValue: "",
    ]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: Self.factoryDefaults)
        pauseAll = defaults.bool(forKey: Key.pauseAll.rawValue)
        showMenuBarIcon = defaults.bool(forKey: Key.showMenuBarIcon.rawValue)
        dockClickToMinimize = defaults.bool(forKey: Key.dockClickToMinimize.rawValue)
        dockRestoreOnClick = defaults.bool(forKey: Key.dockRestoreOnClick.rawValue)
        dockClickAction = DockClickAction(rawValue: defaults.string(forKey: Key.dockClickAction.rawValue) ?? "") ?? .minimizeWindow
        maximizeEnabled = defaults.bool(forKey: Key.maximizeEnabled.rawValue)
        maximizeSecondClick = MaximizeSecondClick(rawValue: defaults.string(forKey: Key.maximizeSecondClick.rawValue) ?? "") ?? .fullscreen
        maximizeOptionForFullscreen = defaults.bool(forKey: Key.maximizeOptionForFullscreen.rawValue)
        maximizeAnimate = defaults.bool(forKey: Key.maximizeAnimate.rawValue)
        switcherRestoreEnabled = defaults.bool(forKey: Key.switcherRestoreEnabled.rawValue)
        switcherOnlyWhenNoVisibleWindows = defaults.bool(forKey: Key.switcherOnlyWhenNoVisibleWindows.rawValue)
        windowSwitcherEnabled = defaults.bool(forKey: Key.windowSwitcherEnabled.rawValue)
        windowSwitcherShortcut = WindowSwitcherShortcut(rawValue: defaults.string(forKey: Key.windowSwitcherShortcut.rawValue) ?? "") ?? .commandTab
        windowSwitcherShowPreviews = defaults.bool(forKey: Key.windowSwitcherShowPreviews.rawValue)
        windowSwitcherIncludeMinimized = defaults.bool(forKey: Key.windowSwitcherIncludeMinimized.rawValue)
        windowSwitcherIncludeAppsWithoutWindows = defaults.bool(forKey: Key.windowSwitcherIncludeAppsWithoutWindows.rawValue)
        islandMusic = defaults.bool(forKey: Key.islandMusic.rawValue)
        islandAirPods = defaults.bool(forKey: Key.islandAirPods.rawValue)
        islandUnlock = defaults.bool(forKey: Key.islandUnlock.rawValue)
        islandArtwork = defaults.bool(forKey: Key.islandArtwork.rawValue)
        islandAlwaysNotch = defaults.bool(forKey: Key.islandAlwaysNotch.rawValue)
        notchMirrorEnabled = defaults.bool(forKey: Key.notchMirrorEnabled.rawValue)
        notchMirrorShowIcon = defaults.bool(forKey: Key.notchMirrorShowIcon.rawValue)
        notchMirrorMirrored = defaults.bool(forKey: Key.notchMirrorMirrored.rawValue)
        notchMirrorSize = defaults.double(forKey: Key.notchMirrorSize.rawValue)
        notchMirrorSpeed = defaults.double(forKey: Key.notchMirrorSpeed.rawValue)
        notchMirrorHotKeyCode = defaults.integer(forKey: Key.notchMirrorHotKeyCode.rawValue)
        notchMirrorHotKeyModifiers = defaults.integer(forKey: Key.notchMirrorHotKeyModifiers.rawValue)
        notchMirrorHotKeyLabel = defaults.string(forKey: Key.notchMirrorHotKeyLabel.rawValue) ?? ""
    }

    private func store(_ key: Key, _ value: Any) {
        defaults.set(value, forKey: key.rawValue)
        onChange?()
    }

    /// Restores every setting to its factory value (permissions and the
    /// login item are system state and are left alone).
    func resetToDefaults() {
        let callback = onChange
        onChange = nil
        for key in Key.allCases where key != .hasCompletedFirstLaunch {
            defaults.removeObject(forKey: key.rawValue)
        }
        pauseAll = defaults.bool(forKey: Key.pauseAll.rawValue)
        showMenuBarIcon = defaults.bool(forKey: Key.showMenuBarIcon.rawValue)
        dockClickToMinimize = defaults.bool(forKey: Key.dockClickToMinimize.rawValue)
        dockRestoreOnClick = defaults.bool(forKey: Key.dockRestoreOnClick.rawValue)
        dockClickAction = .minimizeWindow
        maximizeEnabled = defaults.bool(forKey: Key.maximizeEnabled.rawValue)
        maximizeSecondClick = MaximizeSecondClick(rawValue: defaults.string(forKey: Key.maximizeSecondClick.rawValue) ?? "") ?? .fullscreen
        maximizeOptionForFullscreen = defaults.bool(forKey: Key.maximizeOptionForFullscreen.rawValue)
        maximizeAnimate = defaults.bool(forKey: Key.maximizeAnimate.rawValue)
        switcherRestoreEnabled = defaults.bool(forKey: Key.switcherRestoreEnabled.rawValue)
        switcherOnlyWhenNoVisibleWindows = defaults.bool(forKey: Key.switcherOnlyWhenNoVisibleWindows.rawValue)
        windowSwitcherEnabled = defaults.bool(forKey: Key.windowSwitcherEnabled.rawValue)
        windowSwitcherShortcut = WindowSwitcherShortcut(rawValue: defaults.string(forKey: Key.windowSwitcherShortcut.rawValue) ?? "") ?? .commandTab
        windowSwitcherShowPreviews = defaults.bool(forKey: Key.windowSwitcherShowPreviews.rawValue)
        windowSwitcherIncludeMinimized = defaults.bool(forKey: Key.windowSwitcherIncludeMinimized.rawValue)
        windowSwitcherIncludeAppsWithoutWindows = defaults.bool(forKey: Key.windowSwitcherIncludeAppsWithoutWindows.rawValue)
        islandMusic = defaults.bool(forKey: Key.islandMusic.rawValue)
        islandAirPods = defaults.bool(forKey: Key.islandAirPods.rawValue)
        islandUnlock = defaults.bool(forKey: Key.islandUnlock.rawValue)
        islandArtwork = defaults.bool(forKey: Key.islandArtwork.rawValue)
        islandAlwaysNotch = defaults.bool(forKey: Key.islandAlwaysNotch.rawValue)
        notchMirrorEnabled = defaults.bool(forKey: Key.notchMirrorEnabled.rawValue)
        notchMirrorShowIcon = defaults.bool(forKey: Key.notchMirrorShowIcon.rawValue)
        notchMirrorMirrored = defaults.bool(forKey: Key.notchMirrorMirrored.rawValue)
        notchMirrorSize = defaults.double(forKey: Key.notchMirrorSize.rawValue)
        notchMirrorSpeed = defaults.double(forKey: Key.notchMirrorSpeed.rawValue)
        notchMirrorHotKeyCode = defaults.integer(forKey: Key.notchMirrorHotKeyCode.rawValue)
        notchMirrorHotKeyModifiers = defaults.integer(forKey: Key.notchMirrorHotKeyModifiers.rawValue)
        notchMirrorHotKeyLabel = defaults.string(forKey: Key.notchMirrorHotKeyLabel.rawValue) ?? ""
        onChange = callback
        onChange?()
    }
}
