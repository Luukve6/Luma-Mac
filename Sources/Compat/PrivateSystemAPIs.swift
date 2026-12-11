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

final class LockScreenSpace {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias SpacesOp = @convention(c) (Int32, CFArray) -> Int32
    private typealias WindowsOp = @convention(c) (Int32, CFArray, CFArray) -> Int32

    private static func sym<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    private let connection: Int32
    private let space: UInt64
    private let addWindows: WindowsOp
    private let removeWindows: WindowsOp?
    private var windows: Set<Int> = []

    /// nil when the window server doesn't offer these calls.
    init?() {
        guard let main = Self.sym("CGSMainConnectionID", MainConnection.self),
              let create = Self.sym("CGSSpaceCreate", SpaceCreate.self),
              let setLevel = Self.sym("CGSSpaceSetAbsoluteLevel", SpaceSetLevel.self),
              let show = Self.sym("CGSShowSpaces", SpacesOp.self),
              let add = Self.sym("CGSAddWindowsToSpaces", WindowsOp.self) else { return nil }
        connection = main()
        space = create(connection, 0x1, nil)
        guard space != 0 else { return nil }
        _ = setLevel(connection, space, Int32.max)
        _ = show(connection, [NSNumber(value: space)] as CFArray)
        addWindows = add
        removeWindows = Self.sym("CGSRemoveWindowsFromSpaces", WindowsOp.self)
    }

    func add(_ window: NSWindow) {
        let number = window.windowNumber
        guard number > 0, !windows.contains(number) else { return }
        windows.insert(number)
        _ = addWindows(connection, [NSNumber(value: number)] as CFArray, [NSNumber(value: space)] as CFArray)
    }

    func remove(_ window: NSWindow) {
        let number = window.windowNumber
        guard windows.remove(number) != nil else { return }
        _ = removeWindows?(connection, [NSNumber(value: number)] as CFArray, [NSNumber(value: space)] as CFArray)
    }
}
