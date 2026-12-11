//
//  NotchScreen.swift
//  MacShift
//
//  Finds the built-in display and its notch. With the lid closed there is no
//  built-in display; the mirror then opens under the top edge of the main
//  screen (the one with the menu bar) as a notch-shaped island.
//

import AppKit

enum NotchScreen {
    static func builtIn() -> NSScreen? {
        NSScreen.screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { return false }
            return CGDisplayIsBuiltin(id) != 0
        }
    }

    /// The layout for the current displays, or nil if there is no screen.
    static func layout(scale: CGFloat) -> NotchLayout? {
        guard let screen = builtIn() ?? NSScreen.screens.first else { return nil }
        let frame = screen.frame
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea,
           let notch = NotchLayout.physicalNotch(screenFrame: frame, leftArea: left, rightArea: right,
                                                 safeTop: screen.safeAreaInsets.top) {
            return NotchLayout(notch: notch, hasPhysicalNotch: true, screenTop: frame.maxY, scale: scale)
        }
        let menuBar = frame.maxY - screen.visibleFrame.maxY
        return NotchLayout(notch: NotchLayout.virtualNotch(screenFrame: frame, menuBarHeight: menuBar),
                           hasPhysicalNotch: false, screenTop: frame.maxY, scale: scale)
    }
}
