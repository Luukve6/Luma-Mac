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
        case maximizeRestoreOnSecondClick
        case maximizeOptionForFullscreen
        case maximizeAnimate
        case switcherRestoreEnabled
        case switcherOnlyWhenNoVisibleWindows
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
    @Published var maximizeRestoreOnSecondClick: Bool { didSet { store(.maximizeRestoreOnSecondClick, maximizeRestoreOnSecondClick) } }
    @Published var maximizeOptionForFullscreen: Bool { didSet { store(.maximizeOptionForFullscreen, maximizeOptionForFullscreen) } }
    @Published var maximizeAnimate: Bool { didSet { store(.maximizeAnimate, maximizeAnimate) } }

    @Published var switcherRestoreEnabled: Bool { didSet { store(.switcherRestoreEnabled, switcherRestoreEnabled) } }
    @Published var switcherOnlyWhenNoVisibleWindows: Bool { didSet { store(.switcherOnlyWhenNoVisibleWindows, switcherOnlyWhenNoVisibleWindows) } }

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
        Key.maximizeRestoreOnSecondClick.rawValue: true,
        Key.maximizeOptionForFullscreen.rawValue: true,
        Key.maximizeAnimate.rawValue: true,
        Key.switcherRestoreEnabled.rawValue: true,
        Key.switcherOnlyWhenNoVisibleWindows.rawValue: true,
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
        maximizeRestoreOnSecondClick = defaults.bool(forKey: Key.maximizeRestoreOnSecondClick.rawValue)
        maximizeOptionForFullscreen = defaults.bool(forKey: Key.maximizeOptionForFullscreen.rawValue)
        maximizeAnimate = defaults.bool(forKey: Key.maximizeAnimate.rawValue)
        switcherRestoreEnabled = defaults.bool(forKey: Key.switcherRestoreEnabled.rawValue)
        switcherOnlyWhenNoVisibleWindows = defaults.bool(forKey: Key.switcherOnlyWhenNoVisibleWindows.rawValue)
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
        maximizeRestoreOnSecondClick = defaults.bool(forKey: Key.maximizeRestoreOnSecondClick.rawValue)
        maximizeOptionForFullscreen = defaults.bool(forKey: Key.maximizeOptionForFullscreen.rawValue)
        maximizeAnimate = defaults.bool(forKey: Key.maximizeAnimate.rawValue)
        switcherRestoreEnabled = defaults.bool(forKey: Key.switcherRestoreEnabled.rawValue)
        switcherOnlyWhenNoVisibleWindows = defaults.bool(forKey: Key.switcherOnlyWhenNoVisibleWindows.rawValue)
        onChange = callback
        onChange?()
    }
}
