//
//  WindowSwitcherPlanner.swift
//  MacShift
//
//  Pure logic of the window switcher (no AppKit, unit tested): which item is
//  selected first, how Tab/arrows move the selection, which keys do what
//  while the switcher is open, and how the grid is laid out.
//

import CoreGraphics

/// The shortcut that opens the window switcher.
enum WindowSwitcherShortcut: String, CaseIterable, Identifiable {
    case commandTab   // replaces the native ⌘⇥ app switcher
    case optionTab    // leaves ⌘⇥ alone

    var id: String { rawValue }
    var label: String { self == .commandTab ? "⌘⇥ (replaces the app switcher)" : "⌥⇥ (keeps ⌘⇥ native)" }
    var symbol: String { self == .commandTab ? "⌘⇥" : "⌥⇥" }
    var modifier: CGEventFlags { self == .commandTab ? .maskCommand : .maskAlternate }
}

/// What a key press does while the switcher is open.
enum SwitcherCommand: Equatable {
    case next, previous, left, right, up, down
    case commit, cancel
    case quitApp, closeWindow, hideApp
    case swallow   // any other key: eaten so it doesn't reach the app below

    /// Commands that change windows or apps (need the modifier held).
    var isDestructive: Bool { [.quitApp, .closeWindow, .hideApp].contains(self) }
}

enum WindowSwitcherPlanner {
    static let tabKey: Int64 = 48

    /// First selection when the switcher opens: the window *behind* the
    /// current one (a quick ⌘⇥ goes back to the previous window, like Alt+Tab
    /// on Windows), or the last one when opened with Shift.
    static func initialIndex(count: Int, firstIsFrontmost: Bool, backward: Bool) -> Int {
        guard count > 0 else { return 0 }
        if backward { return count - 1 }
        return firstIsFrontmost && count > 1 ? 1 : 0
    }

    static func step(_ index: Int, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((index + delta) % count + count) % count
    }

    /// Moves within a grid of `columns`; up/down wrap around vertically,
    /// staying in the same column where that column exists.
    static func move(_ index: Int, _ command: SwitcherCommand, count: Int, columns: Int) -> Int {
        guard count > 0 else { return 0 }
        let columns = max(1, columns)
        switch command {
        case .next, .right: return step(index, by: 1, count: count)
        case .previous, .left: return step(index, by: -1, count: count)
        case .down, .up:
            let rows = (count + columns - 1) / columns
            guard rows > 1 else { return index }
            let column = index % columns
            var row = index / columns
            repeat {
                row = command == .down ? (row + 1) % rows : (row - 1 + rows) % rows
            } while row * columns + column >= count
            return row * columns + column
        default: return index
        }
    }

    /// Key mapping while the switcher is open (virtual key codes).
    static func command(forKeyCode code: Int64, shift: Bool) -> SwitcherCommand {
        switch code {
        case tabKey: return shift ? .previous : .next
        case 50: return .previous                // ` — like ⌘⇧⇥
        case 123: return .left
        case 124: return .right
        case 125: return .down
        case 126: return .up
        case 36, 76, 49: return .commit          // Return, Enter, Space
        case 53: return .cancel                  // Esc
        case 12: return .quitApp                 // Q
        case 13: return .closeWindow             // W
        case 4: return .hideApp                  // H
        default: return .swallow
        }
    }

    /// Columns for `count` thumbnails of `cellWidth` (spacing included) in
    /// `availableWidth`; balanced so the last row isn't nearly empty.
    static func columns(count: Int, cellWidth: CGFloat, availableWidth: CGFloat) -> Int {
        guard count > 0 else { return 1 }
        let maxColumns = max(1, Int(availableWidth / cellWidth))
        guard count > maxColumns else { return count }
        let rows = (count + maxColumns - 1) / maxColumns
        return (count + rows - 1) / rows
    }
}
