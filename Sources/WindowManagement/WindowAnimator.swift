//
//  WindowAnimator.swift
//  MacShift
//
//  Animates another app's window between two frames through the
//  Accessibility API, paced by the display's refresh (NSScreen display link,
//  active only while an animation runs — no idle cost).
//
//  Position and size change together every frame, so the window grows
//  from where it is. AX can't set both atomically; driving the steps from
//  the display link sends both requests right after a refresh, so the app
//  normally commits both before the next frame is composited.
//
//  Each resize step is a synchronous round trip in which the app re-lays out
//  its content. If an app is too slow for that, the animation jumps to the
//  end so a heavy window never feels sluggish.
//

import AppKit
import ApplicationServices
import QuartzCore

final class WindowAnimator: NSObject {
    static let duration: TimeInterval = 0.28
    /// A single step slower than this means the app can't animate smoothly.
    private static let slowStep: TimeInterval = 0.05

    private var from: CGRect = .zero
    private var window: AXUIElement?
    private var finalFrame: CGRect = .zero
    private var start: CFTimeInterval = 0
    private var displayLink: CADisplayLink?

    /// Moves `window` from `from` to `target`, animated unless `animated` is false.
    func move(_ window: AXUIElement, from: CGRect, to target: CGRect, animated: Bool, on screen: NSScreen?) {
        finish()
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              let screen = screen ?? NSScreen.main else {
            Self.applyFinal(window, target)
            return
        }
        guard !ScreenGeometry.approximatelyEqual(from, target, tolerance: 1) else {
            Self.applyFinal(window, target)
            return
        }
        self.window = window
        self.from = from
        finalFrame = target
        start = CACurrentMediaTime()
        let link = screen.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
        tick(link)   // first step right away, not one refresh later
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard let window else { finish(); return }
        let t = min(1, (CACurrentMediaTime() - start) / Self.duration)
        if t >= 1 { finish(); return }
        let frame = Self.interpolate(from, finalFrame, Self.easeInOutSine(t))

        let before = CACurrentMediaTime()
        // Send position and size at the same moment from two threads: both
        // requests are then queued in the app together, it handles them in
        // one run-loop pass and renders once — half the round trips per
        // frame, and both changes appear in the same composited frame.
        DispatchQueue.concurrentPerform(iterations: 2) { i in
            if i == 0 { AX.setPosition(window, frame.origin) } else { AX.setSize(window, frame.size) }
        }
        if CACurrentMediaTime() - before > Self.slowStep { finish() }   // app can't keep up
    }

    /// Stops a running animation and puts its window at the final frame.
    private func finish() {
        displayLink?.invalidate()
        displayLink = nil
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

    /// Sine ease-in-out: soft start and landing with the most even step sizes
    /// (peak speed 1.57× average, vs 3× for cubic). Measured on TextEdit and
    /// Firefox, even steps matter most: every step is a re-layout in the
    /// target app, and a large step is where a frame gets dropped or position
    /// and size become visible separately.
    static func easeInOutSine(_ t: Double) -> Double {
        (1 - cos(.pi * t)) / 2
    }

    /// Quartic ease-out (kept for comparison/tests): responds instantly, then a long gentle landing (the
    /// feel of macOS's own window animations). The big steps happen while
    /// the window is still small and cheap to lay out; the expensive large
    /// sizes get small, fine-grained steps.
    static func easeOut(_ t: Double) -> Double {
        let u = 1 - t
        return 1 - u * u * u * u
    }

    /// Cubic ease-in-out (kept for comparison/tests).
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
