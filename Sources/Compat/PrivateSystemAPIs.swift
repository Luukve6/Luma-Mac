//
//  PrivateSystemAPIs.swift
//  Luma
//
//  The only place Luma touches non-public macOS interfaces. Each one is
//  looked up at run time (dlopen/dlsym) and every caller has a fallback, so
//  if Apple removes or changes a symbol, the feature quietly turns off and
//  nothing crashes. No code is injected anywhere and no security feature is
//  bypassed.
//
//  1. DisplayServices — read and set the built-in display's brightness.
//     There is no public API for this on Apple silicon. Fallback: the
//     brightness keys keep their normal macOS behaviour (and its HUD).
//
//  2. CGS spaces (CoreGraphics' window-server spaces) — a window space with
//     an absolute level above everything, so the notch window stays visible
//     on the lock screen of the logged-in user (as the system's own
//     indicators do). It only changes where Luma's own window is drawn; it
//     cannot show anything at the login window or FileVault unlock, where
//     Luma isn't running. Fallback: no lock icon while locked; the unlock
//     animation still plays when the desktop returns.
//
//  Risks: these may change with any macOS update. They are used read-only
//  (brightness: set through the same call the system uses for its own
//  keys) and only for the built-in display and Luma's own window.
//

import AppKit

enum DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let getFn: Get? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let setFn: Set? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }

    /// The built-in display, when it is on (not with the lid closed).
    static var builtInDisplay: CGDirectDisplayID? {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 8)
        guard CGGetActiveDisplayList(8, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    static var isAvailable: Bool { getFn != nil && setFn != nil && builtInDisplay != nil }

    static func get() -> Float? {
        guard let getFn, let display = builtInDisplay else { return nil }
        var value: Float = 0
        return getFn(display, &value) == 0 ? value : nil
    }

    @discardableResult
    static func set(_ value: Float) -> Bool {
        guard let setFn, let display = builtInDisplay else { return false }
        return setFn(display, min(1, max(0, value))) == 0
    }
}

/// Lock screen: a window-server space above the lock screen's shield.
/// The notch window is moved into it, so it stays visible while the Mac is
/// locked (the same technique other notch apps use). This only decides
/// where Luma's own window is drawn; it unlocks nothing and reads nothing
/// from the lock screen.
/// Risk: private SkyLight calls that a macOS update can change or remove.
/// Fallback: without them (init returns nil) the notch simply isn't on the
/// lock screen; the unlock animation still plays after unlocking.
final class LockScreenSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesOp = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddAndRemove = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias WindowsOp = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private static func sym<T>(_ names: [String], _ type: T.Type) -> T? {
        for name in names {
            if let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) { return unsafeBitCast(p, to: type) }
        }
        return nil
    }

    /// The level the system uses for notifications over the lock screen.
    private static let level: Int32 = 400

    private let connection: Int32
    private let space: UInt64
    private let addAndRemove: AddAndRemove?
    private let addWindows: WindowsOp?

    /// nil when the window server doesn't offer these calls.
    init?() {
        guard let main = Self.sym(["SLSMainConnectionID", "CGSMainConnectionID"], MainConnection.self),
              let create = Self.sym(["SLSSpaceCreate", "CGSSpaceCreate"], SpaceCreate.self),
              let setLevel = Self.sym(["SLSSpaceSetAbsoluteLevel", "CGSSpaceSetAbsoluteLevel"], SpaceSetLevel.self),
              let show = Self.sym(["SLSShowSpaces", "CGSShowSpaces"], SpacesOp.self) else { return nil }
        addAndRemove = Self.sym(["SLSSpaceAddWindowsAndRemoveFromSpaces"], AddAndRemove.self)
        addWindows = Self.sym(["SLSAddWindowsToSpaces", "CGSAddWindowsToSpaces"], WindowsOp.self)
        guard addAndRemove != nil || addWindows != nil else { return nil }
        connection = main()
        space = create(connection, 1, nil)
        guard space != 0 else { return nil }
        let levelResult = setLevel(connection, space, Self.level)
        let showResult = show(connection, [NSNumber(value: space)] as CFArray)
        Log.core.debug("lock space \(self.space) level=\(levelResult) show=\(showResult)")
    }

    /// Moves the window into the space (out of the normal ones, so it is
    /// drawn only there, above everything). Safe to call again.
    func add(_ window: NSWindow) {
        let number = window.windowNumber
        guard number > 0 else { return }
        let windows = [NSNumber(value: number)] as CFArray
        let result: Int32
        if let addAndRemove {
            result = addAndRemove(connection, space, windows, 7)
        } else {
            result = addWindows?(connection, windows, [NSNumber(value: space)] as CFArray) ?? -1
        }
        Log.core.debug("lock space add window \(number) result=\(result)")
    }
}

/// AirPods pictures: the product images macOS itself shows in its headphone
/// settings, read at runtime from the system's own asset catalogs (nothing
/// is copied into Luma). Risk: the catalogs live in private frameworks and
/// a macOS update can rename or drop them. Fallback: nil, and the notch
/// shows the SF Symbol instead.
enum AirPodsArt {
    private static let sources: [String: [(framework: String, left: String, right: String)]] = [
        "airpods.pro": [("HeadphoneSettingsUI", "B788_airpod_left", "B788_airpod_right"),
                        ("HeadphoneCommonUIKit", "B698-Left", "B698-Right")],
        "airpods": [("HeadphoneCommonUIKit", "B768-Left", "B768-Right")],
    ]
    private static var cache: [String: (NSImage, NSImage)] = [:]

    static func buds(for symbol: String) -> (left: NSImage, right: NSImage)? {
        if let hit = cache[symbol] { return hit }
        for source in sources[symbol] ?? [] {
            guard let bundle = Bundle(path: "/System/Library/PrivateFrameworks/\(source.framework).framework"),
                  let left = bundle.image(forResource: source.left),
                  let right = bundle.image(forResource: source.right) else { continue }
            cache[symbol] = (left, right)
            return (left, right)
        }
        return nil
    }
}
