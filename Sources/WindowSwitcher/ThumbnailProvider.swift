//
//  ThumbnailProvider.swift
//  MacShift
//
//  Window previews through ScreenCaptureKit, the public API for capturing
//  other apps' windows. It requires the Screen Recording permission; without
//  it the switcher shows app icons and titles instead, and nothing is
//  captured. Captures run only while the switcher is open, at thumbnail
//  resolution, and are discarded when it closes — nothing stays in memory
//  and nothing ever leaves the Mac.
//

import AppKit
import ScreenCaptureKit

final class ThumbnailProvider {
    /// Longest side of a thumbnail in points (captured at the display's scale).
    var maxPointSize = CGSize(width: 240, height: 150)

    private var generation = 0

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Captures every listed on-screen window; `deliver` is called on the
    /// main queue once per window as soon as its image is ready.
    func capture(windowIDs: [CGWindowID], scale: CGFloat, deliver: @escaping (CGWindowID, CGImage) -> Void) {
        guard !windowIDs.isEmpty, Self.hasPermission else { return }
        generation += 1
        let current = generation
        let wanted = Set(windowIDs)
        let maxSize = maxPointSize
        SCShareableContent.getExcludingDesktopWindows(true, onScreenWindowsOnly: true) { [weak self] content, error in
            guard let content, error == nil else {
                Log.switcher.debug("shareable content unavailable: \(String(describing: error), privacy: .public)")
                return
            }
            for window in content.windows where wanted.contains(window.windowID) {
                let config = SCStreamConfiguration()
                let fit = min(maxSize.width / max(1, window.frame.width), maxSize.height / max(1, window.frame.height), 1)
                config.width = max(1, Int(window.frame.width * fit * scale))
                config.height = max(1, Int(window.frame.height * fit * scale))
                config.showsCursor = false
                config.capturesShadowsOnly = false
                config.ignoreShadowsSingleWindow = true
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let id = window.windowID
                SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { image, _ in
                    guard let image else { return }
                    DispatchQueue.main.async {
                        guard let self, self.generation == current else { return }
                        deliver(id, image)
                    }
                }
            }
        }
    }

    /// Drops pending deliveries (the switcher closed).
    func cancel() { generation += 1 }
}
