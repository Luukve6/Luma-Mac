//
//  main.swift (logic tests)
//  MacShift
//
//  Dependency-free test runner for the pure decision logic. Built and run
//  by `./build.sh test` (XCTest is not required, so the Command Line Tools
//  are enough). Exit code is non-zero on any failure.
//

import Foundation
import CoreGraphics

var failures = 0
var passes = 0

func expect(_ condition: @autoclosure () -> Bool, _ name: String, line: Int = #line) {
    if condition() { passes += 1 } else { failures += 1; print("FAIL [\(line)] \(name)") }
}

// MARK: Dock click planner

func snap(front: Bool, hidden: Bool = false, visible: Int, minimized: Int) -> DockClickSnapshot {
    DockClickSnapshot(isFrontmost: front, isHidden: hidden, visibleWindowCount: visible, minimizedWindowCount: minimized)
}

expect(DockClickPlanner.decide(snap(front: true, visible: 1, minimized: 0), minimizeEnabled: true, restoreEnabled: true) == .minimizeAfterMouseUp,
       "active app with a visible window is minimized")
expect(DockClickPlanner.decide(snap(front: false, visible: 1, minimized: 0), minimizeEnabled: true, restoreEnabled: true) == .none,
       "inactive app with visible windows is only activated by macOS")
expect(DockClickPlanner.decide(snap(front: true, visible: 0, minimized: 1), minimizeEnabled: true, restoreEnabled: true) == .restoreNow,
       "second click restores the minimized window")
expect(DockClickPlanner.decide(snap(front: false, visible: 0, minimized: 2), minimizeEnabled: true, restoreEnabled: true) == .restoreNow,
       "inactive app with only minimized windows restores one")
expect(DockClickPlanner.decide(snap(front: true, visible: 0, minimized: 1), minimizeEnabled: true, restoreEnabled: false) == .none,
       "restore disabled leaves macOS behaviour")
expect(DockClickPlanner.decide(snap(front: true, visible: 1, minimized: 0), minimizeEnabled: false, restoreEnabled: true) == .none,
       "minimize disabled leaves macOS behaviour")
expect(DockClickPlanner.decide(snap(front: true, hidden: true, visible: 0, minimized: 0), minimizeEnabled: true, restoreEnabled: true) == .none,
       "hidden app is unhidden by the Dock itself")
expect(DockClickPlanner.decide(snap(front: true, visible: 0, minimized: 0), minimizeEnabled: true, restoreEnabled: true) == .none,
       "app without windows: Dock/app reopen handles it")
expect(DockClickPlanner.decide(snap(front: true, visible: 1, minimized: 3), minimizeEnabled: true, restoreEnabled: true) == .minimizeAfterMouseUp,
       "multi-window: a visible window wins over restoring")
var undo = snap(front: true, visible: 1, minimized: 1); undo.canUndoLastMinimize = true
expect(DockClickPlanner.decide(undo, minimizeEnabled: true, restoreEnabled: true) == .restoreNow,
       "multi-window: second click restores the window just minimized")
expect(DockClickPlanner.decide(undo, minimizeEnabled: true, restoreEnabled: false) == .none,
       "multi-window undo respects the restore setting")
expect(DockClickPlanner.isPlainClick(distance: 2, duration: 0.15), "short click counts")
expect(!DockClickPlanner.isPlainClick(distance: 40, duration: 0.2), "drag is not a click")
expect(!DockClickPlanner.isPlainClick(distance: 0, duration: 1.2), "long press (Dock menu) is not a click")

// MARK: App switcher planner

func ctx(cmd: Bool = false, flags: Double = 0.1, mouse: Double = 5, key: Double = 0.4, dock: Bool = false, visible: Int = 0, minimized: Int = 1) -> ActivationContext {
    ActivationContext(commandHeld: cmd, secondsSinceFlagsChanged: flags, secondsSinceMouseDown: mouse, secondsSinceKeyDown: key,
                      recentDockInteraction: dock, visibleWindowCount: visible, minimizedWindowCount: minimized)
}

expect(SwitcherRestorePlanner.shouldRestore(ctx(), onlyWhenNoVisibleWindows: true), "⌘⇥ to app with only minimized windows restores")
expect(SwitcherRestorePlanner.shouldRestore(ctx(cmd: true, flags: 3), onlyWhenNoVisibleWindows: true), "⌘ still held counts as switcher")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(dock: true), onlyWhenNoVisibleWindows: true), "never undo a Dock action")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(flags: 0.3, mouse: 0.1), onlyWhenNoVisibleWindows: true), "mouse activation is not ⌘⇥")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(flags: 4, key: 5), onlyWhenNoVisibleWindows: true), "Finder launch is not ⌘⇥")
expect(SwitcherRestorePlanner.shouldRestore(ctx(flags: 0.85, key: 1.2), onlyWhenNoVisibleWindows: true), "slow activation (0.85 s, measured) still counts")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(flags: 1.0, key: 0.2), onlyWhenNoVisibleWindows: true), "Spotlight: Return typed after ⌘ release is not ⌘⇥")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(visible: 1), onlyWhenNoVisibleWindows: true), "visible window present → nothing")
expect(SwitcherRestorePlanner.shouldRestore(ctx(visible: 1), onlyWhenNoVisibleWindows: false), "option off → restore anyway")
expect(!SwitcherRestorePlanner.shouldRestore(ctx(minimized: 0), onlyWhenNoVisibleWindows: true), "nothing minimized → nothing")

// MARK: Maximize planner

let visibleFrame = CGRect(x: 0, y: 38, width: 1470, height: 880)
let small = CGRect(x: 200, y: 200, width: 800, height: 500)
expect(MaximizePlanner.decide(current: small, target: visibleFrame, saved: nil, restoreOnSecondClick: true) == .maximize(to: visibleFrame),
       "normal window maximizes to visible frame")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, restoreOnSecondClick: true) == .restore(to: small),
       "maximized window restores saved frame")
expect(MaximizePlanner.decide(current: visibleFrame.insetBy(dx: 4, dy: 6), target: visibleFrame, saved: small, restoreOnSecondClick: true) == .restore(to: small),
       "size-increment rounding still counts as maximized")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, restoreOnSecondClick: false) == .none,
       "restore disabled → second click does nothing")
if case .restore(let f) = MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: nil, restoreOnSecondClick: true) {
    expect(visibleFrame.contains(f) && f.width < visibleFrame.width, "unknown original → centred default frame")
} else { expect(false, "unknown original → restore") }
expect(MaximizePlanner.isInTrafficLightRegion(CGPoint(x: 260, y: 214), windowFrame: small), "point near top-left is candidate")
expect(!MaximizePlanner.isInTrafficLightRegion(CGPoint(x: 600, y: 400), windowFrame: small), "point in content is not candidate")

// MARK: Animation

expect(WindowAnimator.easeInOut(0) == 0 && WindowAnimator.easeInOut(1) == 1, "easing starts at 0 and ends at 1")
expect(abs(WindowAnimator.easeInOut(0.5) - 0.5) < 0.001, "ease-in-out is symmetric")
expect(WindowAnimator.easeInOut(0.1) < 0.1, "ease-in-out starts gently")
let grow = WindowAnimator.plan(from: small, to: visibleFrame)
expect(grow.map(\.kind) == [.slide, .resize], "maximize: slide first, then grow")
expect(grow[0].to.size == small.size && grow[0].to.origin == visibleFrame.origin, "slide keeps the size")
expect(grow[1].from.origin == grow[1].to.origin, "grow keeps the top-left fixed (no edge wobble)")
let shrink = WindowAnimator.plan(from: visibleFrame, to: small)
expect(shrink.map(\.kind) == [.resize, .slide], "restore: shrink first, then slide")
expect(shrink[0].from.origin == shrink[0].to.origin, "shrink keeps the top-left fixed")
expect(WindowAnimator.plan(from: small, to: small).isEmpty, "no-op needs no animation")
expect(WindowAnimator.interpolate(small, visibleFrame, 0) == small, "interpolation starts at the original frame")
expect(WindowAnimator.interpolate(small, visibleFrame, 1) == visibleFrame, "interpolation ends at the target frame")
let mid = WindowAnimator.interpolate(small, visibleFrame, 0.5)
expect(mid.width > small.width && mid.width < visibleFrame.width, "halfway frame is in between")

// MARK: Geometry

let primaryHeight: CGFloat = 956
let appKit = CGRect(x: 0, y: 0, width: 1470, height: 918)   // visible frame above a bottom Dock
let ax = ScreenGeometry.axRect(fromAppKit: appKit, primaryHeight: primaryHeight)
expect(ax == CGRect(x: 0, y: 38, width: 1470, height: 918), "AppKit→AX flip (menu bar on top)")
expect(ScreenGeometry.appKitRect(fromAX: ax, primaryHeight: primaryHeight) == appKit, "flip round-trips")
let secondary = CGRect(x: 1470, y: -200, width: 1920, height: 1080)  // external display, lower
expect(ScreenGeometry.axRect(fromAppKit: secondary, primaryHeight: primaryHeight).minY == primaryHeight - secondary.maxY,
       "secondary display flip uses primary height")

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
