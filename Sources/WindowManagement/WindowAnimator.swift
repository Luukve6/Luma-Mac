//
//  WindowAnimator.swift
//  MacShift
//
//  Animates another app's window between two frames through the
//  Accessibility API, paced by the display's refresh (NSScreen display link,
//  active only while an animation runs — no idle cost).
//
//  Why two phases: AX can't set position and size atomically. Changing both
//  every frame makes the window briefly show "new position, old size" (or
//  the reverse), so the far edges wobble a few pixels each frame. Instead:
//    • maximize: slide to the target corner (position only — the window
//      server moves it, no app redraw, perfectly smooth), then grow with the
//      top-left corner fixed (size only — no edge ever moves backwards);
//    • restore: shrink with the top-left fixed, then slide into place.
//
//  Each resize step is a synchronous round trip in which the app re-lays out
//  its content. If an app is too slow for that, the animation jumps to the
//  end so a heavy window never feels sluggish.
//

import AppKit
import ApplicationServices
import QuartzCore

final class WindowAnimator: NSObject {
    static let slideDuration: TimeInterval = 0.12
    static let resizeDuration: TimeInterval = 0.20
    /// A single step slower than this means the app can't animate smoothly.
    private static let slowStep: TimeInterval = 0.05

    enum Kind { case slide, resize }
    struct Phase {
        let kind: Kind
        let from: CGRect
        let to: CGRect
        let duration: TimeInterval
    }

    private var window: AXUIElement?
    private var finalFrame: CGRect = .zero
    private var phases: [Phase] = []
    private var phaseStart: CFTimeInterval = 0
    private var displayLink: CADisplayLink?

    /// Moves `window` from `from` to `target`, animated unless `animated` is false.
    func move(_ window: AXUIElement, from: CGRect, to target: CGRect, animated: Bool, on screen: NSScreen?) {
        finish()
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let screen = screen ?? NSScreen.main else {
            Self.applyFinal(window, target)
            return
        }
        self.window = window
        finalFrame = target
        phases = Self.plan(from: from, to: target)
        guard !phases.isEmpty else { Self.applyFinal(window, target); return }
        phaseStart = CACurrentMediaTime()
        let link = screen.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    /// Splits an animation into a slide phase and a resize phase whose order
    /// depends on whether the window grows or shrinks. Pure — unit tested.
    static func plan(from: CGRect, to: CGRect) -> [Phase] {
        let moves = hypot(to.minX - from.minX, to.minY - from.minY) >= 2
        let resizes = abs(to.width - from.width) >= 2 || abs(to.height - from.height) >= 2
        let grows = to.width * to.height >= from.width * from.height
        var result: [Phase] = []
        if grows {
            // Slide to the target origin, then grow toward the bottom-right.
            let slid = CGRect(origin: to.origin, size: from.size)
            if moves { result.append(Phase(kind: .slide, from: from, to: slid, duration: slideDuration)) }
            if resizes { result.append(Phase(kind: .resize, from: moves ? slid : from, to: to, duration: resizeDuration)) }
        } else {
            // Shrink in place (top-left fixed), then slide to the target origin.
            let shrunk = CGRect(origin: from.origin, size: to.size)
            if resizes { result.append(Phase(kind: .resize, from: from, to: shrunk, duration: resizeDuration)) }
            if moves { result.append(Phase(kind: .slide, from: resizes ? shrunk : from, to: to, duration: slideDuration)) }
        }
        return result
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let window, let phase = phases.first else { finish(); return }
        let t = min(1, (CACurrentMediaTime() - phaseStart) / phase.duration)
        let frame = Self.interpolate(phase.from, phase.to, Self.easeInOut(t))

        let before = CACurrentMediaTime()
        switch phase.kind {
        case .slide: AX.setPosition(window, frame.origin)
        case .resize: AX.setSize(window, frame.size)
        }
        if phase.kind == .resize, CACurrentMediaTime() - before > Self.slowStep {
            finish()   // the app can't keep up — don't drag it out
            return
        }
        if t >= 1 {
            phases.removeFirst()
            phaseStart = CACurrentMediaTime()
            if phases.isEmpty { finish() }
        }
    }

    /// Stops a running animation and puts its window at the final frame.
    private func finish() {
        displayLink?.invalidate()
        displayLink = nil
        phases = []
        if let window {
            self.window = nil
            Self.applyFinal(window, finalFrame)
        }
    }

    private static func applyFinal(_ window: AXUIElement, _ frame: CGRect) {
        // Position → size → position: the last move corrects any clamping an
        // app applied while resizing (apps enforce their own min/max sizes).
        AX.setPosition(window, frame.origin)
        AX.setSize(window, frame.size)
        AX.setPosition(window, frame.origin)
    }

    /// Cubic ease-in-out: gentle start and landing, no visible "snap".
    static func easeInOut(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    static func interpolate(_ a: CGRect, _ b: CGRect, _ p: Double) -> CGRect {
        let p = CGFloat(p)
        return CGRect(x: a.minX + (b.minX - a.minX) * p,
                      y: a.minY + (b.minY - a.minY) * p,
                      width: a.width + (b.width - a.width) * p,
                      height: a.height + (b.height - a.height) * p).integral
    }
}
