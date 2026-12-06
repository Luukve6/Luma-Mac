//
//  Tweak.swift
//  MacShift
//
//  A tweak is one self-contained behaviour change. The TweakManager is the
//  only caller of start()/stop(); a tweak must release every observer,
//  monitor and event tap in stop() so that a stopped tweak costs nothing.
//

import Foundation

protocol Tweak: AnyObject {
    /// Stable identifier, used in diagnostics.
    var id: String { get }
    /// Whether the tweak cannot work without Accessibility permission.
    var requiresAccessibility: Bool { get }
    /// Whether the tweak is currently running.
    var isRunning: Bool { get }

    /// Whether the user setting asks for this tweak to run.
    func isWanted(_ settings: SettingsStore) -> Bool
    /// Applies sub-settings while running (cheap, called on every change).
    func apply(_ settings: SettingsStore)

    func start()
    func stop()
}
