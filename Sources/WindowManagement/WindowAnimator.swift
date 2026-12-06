//
//  WindowAnimator.swift
//  MacShift
//
//  Animates another app's window from one frame to another through the
//  Accessibility API: a short ease-out sequence of position/size updates,
//  paced by a timer that exists only while an animation runs (no idle cost).
//
//  Every step is a synchronous round trip to the app, which has to lay out
//  its content at each size. Apps that resize slowly therefore can't keep
//  up; when a step takes too long the animation jumps straight to the end,
//  so a heavy window never feels sluggish.
//

import AppKit
import ApplicationServices

final class WindowAnimator {
    static let duration: TimeInterval = 0.22
    private static let frameInterval: TimeInterval = 1.0 / 60.0
    /// A single step slower than this means the app can't animate smoothly.
    private static let slowStep: TimeInterval = 0.05

    private struct Running {
        let window: AXUIElement
        let from: CGRect
        let to: CGRect
        let start: CFTimeInterval
        let timer: DispatchSourceTimer
    }
    private var running: Running?

    /// Moves `window` to `target`, animated unless `animated` is false.
    func move(_ window: AXUIElement, from: CGRect, to target: CGRect, animated: Bool) {
        finishCurrent()
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            Self.apply(window, target, final: true)
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        running = Running(window: window, from: from, to: target, start: CACurrentMediaTime(), timer: timer)
        timer.schedule(deadline: .now(), repeating: Self.frameInterval, leeway: .milliseconds(2))
        timer.setEventHandler { [weak self] in self?.step() }
        timer.resume()
    }

    private func step() {
        guard let run = running else { return }
        let t = min(1, (CACurrentMediaTime() - run.start) / Self.duration)
        if t >= 1 { finishCurrent(); return }

        let frame = Self.interpolate(run.from, run.to, Self.easeOut(t))
        let before = CACurrentMediaTime()
        Self.apply(run.window, frame, final: false)
        if CACurrentMediaTime() - before > Self.slowStep { finishCurrent() }
    }

    /// Stops a running animation and puts its window at its final frame.
    private func finishCurrent() {
        guard let run = running else { return }
        running = nil
        run.timer.cancel()
        Self.apply(run.window, run.to, final: true)
    }

    private static func apply(_ window: AXUIElement, _ frame: CGRect, final: Bool) {
        // Position → size (→ position): moving first lets the size fit on the
        // destination screen; the final move corrects clamping an app applied
        // while resizing. Min/max sizes are enforced by the app itself.
        AX.setPosition(window, frame.origin)
        AX.setSize(window, frame.size)
        if final { AX.setPosition(window, frame.origin) }
    }

    /// Cubic ease-out: fast start, gentle landing — like native zoom.
    static func easeOut(_ t: Double) -> Double {
        let u = 1 - t
        return 1 - u * u * u
    }

    static func interpolate(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        let p = CGFloat(p)
        return CGRect(x: a.minX + (b.minX - a.minX) * p,
                      y: a.minY + (b.minY - a.minY) * p,
                      width: a.width + (b.width - a.width) * p,
                      height: a.height + (b.height - a.height) * p).integral
    }
}
