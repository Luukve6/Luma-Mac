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
expect(MaximizePlanner.decide(current: small, target: visibleFrame, saved: nil, secondClick: .fullscreen) == .maximize(to: visibleFrame),
       "normal window maximizes to visible frame")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, secondClick: .fullscreen) == .fullscreen,
       "maximized window → second click goes full screen")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, secondClick: .fullscreen, option: true) == .restore(to: small),
       "maximized window → ⌥-click restores the original size")
expect(MaximizePlanner.decide(current: small, target: visibleFrame, saved: nil, secondClick: .fullscreen, option: true) == .fullscreen,
       "normal window → ⌥-click goes full screen")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, secondClick: .restore) == .restore(to: small),
       "restore mode: maximized window restores saved frame")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, secondClick: .restore, option: true) == .fullscreen,
       "restore mode: ⌥-click on maximized goes full screen")
expect(MaximizePlanner.decide(current: visibleFrame.insetBy(dx: 4, dy: 6), target: visibleFrame, saved: small, secondClick: .restore) == .restore(to: small),
       "size-increment rounding still counts as maximized")
expect(MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: small, secondClick: .nothing) == .none,
       "nothing mode → second click does nothing")
if case .restore(let f) = MaximizePlanner.decide(current: visibleFrame, target: visibleFrame, saved: nil, secondClick: .restore) {
    expect(visibleFrame.contains(f) && f.width < visibleFrame.width, "unknown original → centred default frame")
} else { expect(false, "unknown original → restore") }
expect(MaximizePlanner.isInTrafficLightRegion(CGPoint(x: 260, y: 214), windowFrame: small), "point near top-left is candidate")
expect(!MaximizePlanner.isInTrafficLightRegion(CGPoint(x: 600, y: 400), windowFrame: small), "point in content is not candidate")

// MARK: Animation

expect(WindowAnimator.easeInOut(0) == 0 && WindowAnimator.easeInOut(1) == 1, "easing starts at 0 and ends at 1")
expect(abs(WindowAnimator.easeInOut(0.5) - 0.5) < 0.001, "ease-in-out is symmetric")
expect(WindowAnimator.easeInOut(0.1) < 0.1, "ease-in-out starts gently")
expect(abs(WindowAnimator.easeInOutSine(0)) < 1e-9 && abs(WindowAnimator.easeInOutSine(1) - 1) < 1e-9, "sine easing spans 0…1")
expect(abs(WindowAnimator.easeInOutSine(0.5) - 0.5) < 1e-9, "sine easing is symmetric")
expect(WindowAnimator.easeOut(0) == 0 && WindowAnimator.easeOut(1) == 1, "ease-out starts at 0 and ends at 1")
expect(WindowAnimator.easeOut(0.1) > 0.3, "ease-out responds immediately")
expect(WindowAnimator.easeOut(0.9) > 0.999, "ease-out lands gently")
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

// MARK: Window switcher

typealias WSP = WindowSwitcherPlanner
expect(WSP.initialIndex(count: 5, firstIsFrontmost: true, backward: false) == 1, "quick ⌘⇥ selects the previous window")
expect(WSP.initialIndex(count: 5, firstIsFrontmost: false, backward: false) == 0, "front app without windows: first window")
expect(WSP.initialIndex(count: 1, firstIsFrontmost: true, backward: false) == 0, "single window stays selected")
expect(WSP.initialIndex(count: 5, firstIsFrontmost: true, backward: true) == 4, "⌘⇧⇥ starts at the last window")
expect(WSP.initialIndex(count: 0, firstIsFrontmost: false, backward: true) == 0, "empty list is safe")
expect(WSP.move(4, .next, count: 5, columns: 3) == 0, "Tab wraps to the first")
expect(WSP.move(0, .previous, count: 5, columns: 3) == 4, "⇧Tab wraps to the last")
expect(WSP.move(1, .down, count: 5, columns: 3) == 4, "down moves one row")
expect(WSP.move(2, .down, count: 5, columns: 3) == 2, "down skips a missing cell and wraps to the same column")
expect(WSP.move(0, .up, count: 5, columns: 3) == 3, "up wraps to the last row")
expect(WSP.move(1, .down, count: 3, columns: 3) == 1, "single row: up/down do nothing")
expect(WSP.command(forKeyCode: 48, shift: true) == .previous, "⇧Tab goes back")
expect(WSP.command(forKeyCode: 53, shift: false) == .cancel, "Esc cancels")
expect(WSP.command(forKeyCode: 12, shift: false) == .quitApp, "Q quits")
expect(WSP.command(forKeyCode: 0, shift: false) == .swallow, "other keys are swallowed")
expect(SwitcherCommand.quitApp.isDestructive && !SwitcherCommand.next.isDestructive, "Q/W/M/H need the modifier")
expect(WSP.columns(count: 3, cellWidth: 262, availableWidth: 1300) == 3, "few windows: one row")
expect(WSP.columns(count: 7, cellWidth: 262, availableWidth: 1300) == 4, "7 windows on a 4-wide screen: balanced 4+3")
expect(WSP.columns(count: 10, cellWidth: 262, availableWidth: 1300) == 4, "10 windows: 4+4+2 (max 4 wide)")
expect(WSP.columns(count: 5, cellWidth: 262, availableWidth: 100) == 1, "narrow screen: one column")

// MARK: Notch Mirror layout

// MacBook Air 13" (1470 × 956 pt): menu bar / notch band 33 pt.
let airFrame = CGRect(x: 0, y: 0, width: 1470, height: 956)
let airNotch = NotchLayout.physicalNotch(screenFrame: airFrame,
    leftArea: CGRect(x: 0, y: 923, width: 640, height: 33), rightArea: CGRect(x: 830, y: 923, width: 640, height: 33), safeTop: 33)
expect(airNotch == CGRect(x: 640, y: 923, width: 190, height: 33), "notch is the gap between the auxiliary areas")
let offsetNotch = NotchLayout.physicalNotch(screenFrame: airFrame.offsetBy(dx: 1920, dy: 0),
    leftArea: CGRect(x: 0, y: 923, width: 640, height: 33), rightArea: CGRect(x: 830, y: 923, width: 640, height: 33), safeTop: 33)
expect(offsetNotch?.minX == 1920 + 640, "screen-relative auxiliary areas are moved to global coordinates")
expect(NotchLayout.physicalNotch(screenFrame: airFrame, leftArea: .zero, rightArea: .zero, safeTop: 0) == nil, "no safe area → no notch")
let nl = NotchLayout(notch: airNotch!, hasPhysicalNotch: true, screenTop: 956, scale: 1)
expect(nl.cameraSize == CGSize(width: 320, height: 240), "camera view is 320 × 240 at scale 1")
expect(nl.collapsedSize == CGSize(width: 190, height: 33), "collapsed island is exactly the notch")
expect(nl.expandedSize == CGSize(width: 336, height: 33 + 2 + 240 + 8), "expanded island wraps the camera below the notch band")
expect(nl.wideSize.height == 33 && nl.wideSize.width == 336, "first phase widens at notch height")
expect(nl.panelFrame.maxY == 956, "panel top is flush with the screen's top edge")
expect(abs(nl.panelFrame.midX - airNotch!.midX) <= 0.5, "panel is centered on the notch")
let big = NotchLayout(notch: airNotch!, hasPhysicalNotch: true, screenTop: 956, scale: 1.5)
expect(big.cameraSize == CGSize(width: 480, height: 360) && big.panelFrame.width > nl.panelFrame.width, "size setting scales the mirror")
let vn = NotchLayout.virtualNotch(screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080), menuBarHeight: 24)
expect(vn == CGRect(x: 865, y: 1056, width: 190, height: 24), "no notch: virtual notch centered under the top edge")

// MARK: Notch geometry

var ig = IslandGeometry(notch: CGRect(x: 645.5, y: 924, width: 179, height: 32), screenTop: 956)
expect(ig.size(.collapsed) == CGSize(width: 179, height: 32), "collapsed island is the notch")
expect(ig.size(.music) == CGSize(width: 253, height: 33), "music activity is Alcove's 253 × 33 around a 179 × 32 notch")
expect(ig.size(.status).width > ig.size(.hud).width, "battery messages are wider than the HUD (room for the text)")
expect(ig.size(.compact) == ig.size(.music), "lock / AirPods have the music activity's size (as Alcove)")
expect(ig.size(.musicExpanded) == CGSize(width: 345, height: 175), "player is Alcove's 345 × 175 by default")
expect(abs(ig.islandRect(.music).midX - 735) < 0.01 && ig.islandRect(.music).maxY == 956, "island is centered on the notch, flush with the top edge")
expect(ig.maxFrame.contains(ig.islandRect(.musicVolume)) && ig.maxFrame.contains(ig.islandRect(.selfie)), "panel can hold every state")
expect(ig.size(.musicVolume).height == ig.size(.musicExpanded).height + NotchMetrics.volumeRowHeight, "volume row adds its height")
expect(ig.tightFrame(.music).maxY == 956 && ig.tightFrame(.music).width >= ig.islandRect(.music).width, "tight panel wraps the activity")
expect(abs(ig.frame(around: [.music, .selfie]).midX - 735) < 0.001, "transition frame stays centred on the notch (no sub-point shift)")
expect(ig.compactStyle == .full, "unmeasured menu bar: full activity")
ig.availableWing = 20
expect(ig.compactStyle == .waveOnly && ig.size(.music).width == 179 + 40, "little room: narrower activity, waveform only")
ig.availableWing = 4
expect(ig.compactStyle == .under && NotchActivity.music.shape(ig.compactStyle) == .musicUnder, "no room: strip under the menu bar")
ig.metrics.expandedWidth = 400
expect(ig.size(.musicExpanded).width == 400, "player width follows the setting")

// MARK: Activity priorities

var st = ActivityState()
expect(st.resolved == .idle, "nothing going on: idle")
st.hasMedia = true
expect(st.resolved == .music, "music playing: compact")
st.playerOpen = true; st.volumeRow = true
expect(st.resolved == .musicExpanded(volumeRow: true), "player open with volume row")
st.hud = .volume
expect(st.resolved == .hud(.volume), "volume HUD over the player")
st.hud = nil
expect(st.resolved == .musicExpanded(volumeRow: true), "HUD gone: back to the player, not to idle")
st.selfieOpen = true
expect(st.resolved == .selfie, "selfie over music")
st.transient = .battery(.charging(lowPower: false), level: 80)
expect(st.resolved == .selfie, "charging doesn't interrupt the selfie")
st.locked = true
expect(st.resolved == .locked, "lock wins over everything")
st.locked = false; st.selfieOpen = false; st.unlocking = true
expect(st.resolved == .unlocking, "unlock animation after unlocking")
st.unlocking = false
expect(st.resolved == .battery(.charging(lowPower: false), level: 80), "then the pending activity")
st.transient = nil
expect(st.resolved == .musicExpanded(volumeRow: true), "then music again")

print("\(passes) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
