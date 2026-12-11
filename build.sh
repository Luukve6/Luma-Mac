#!/bin/bash
#
# Luma Tools — reproducible build script.
#
#   ./build.sh            optimized arm64 release, signed locally → build/Luma.app
#   ./build.sh test       compile and run the logic tests
#   ./build.sh icon       regenerate Resources/AppIcon.icns
#
# Requirements: Xcode Command Line Tools (swiftc). No Xcode project, no
# package manager, no third-party dependencies.
#
# Signing: uses the identity in $MACSHIFT_SIGN if set, otherwise a stable
# local self-signed identity "MacShift Local Signing" if it exists in the
# keychain, otherwise ad-hoc ("-"). A stable identity keeps the
# Accessibility grant valid across rebuilds; ad-hoc signatures change with
# every build, so macOS asks for the permission again.
#
set -euo pipefail
cd "$(dirname "$0")"

APP=Luma
BUILD=build
BUNDLE="$BUILD/$APP.app"
TARGET="arm64-apple-macos14.0"
SOURCES=$(find Sources -name '*.swift' | sort)

icon() {
    local tmp; tmp=$(mktemp -d)
    swift Scripts/make_icon.swift "$tmp/icon_1024.png" 1024
    local set="$tmp/AppIcon.iconset"; mkdir -p "$set"
    for s in 16 32 128 256 512; do
        sips -z $s $s "$tmp/icon_1024.png" --out "$set/icon_${s}x${s}.png" >/dev/null
        sips -z $((s*2)) $((s*2)) "$tmp/icon_1024.png" --out "$set/icon_${s}x${s}@2x.png" >/dev/null
    done
    iconutil -c icns "$set" -o Resources/AppIcon.icns
    cp "$tmp/icon_1024.png" docs/icon.png
    rm -rf "$tmp"
    echo "Icon: Resources/AppIcon.icns"
}

tests() {
    mkdir -p "$BUILD"
    # Logic files are compiled together with the test runner (no XCTest needed).
    swiftc -O -target "$TARGET" -o "$BUILD/LogicTests" \
        Sources/Utilities/ScreenGeometry.swift \
        Sources/Dock/DockClickPlanner.swift \
        Sources/AppSwitcher/SwitcherRestorePlanner.swift \
        Sources/WindowManagement/MaximizePlanner.swift \
        Sources/WindowManagement/WindowAnimator.swift \
        Sources/WindowSwitcher/WindowSwitcherPlanner.swift \
        Sources/NotchMirror/NotchLayout.swift \
        Sources/Notch/NotchGeometry.swift \
        Sources/Notch/NotchActivity.swift \
        Sources/Utilities/AX.swift \
        Tests/main.swift
    "$BUILD/LogicTests"
}

release() {
    [ -f Resources/AppIcon.icns ] || icon
    VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
    echo "── Building $APP $VERSION ($TARGET) ──"
    rm -rf "$BUNDLE"
    mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

    # shellcheck disable=SC2086
    swiftc -O -wmo -target "$TARGET" -module-name "$APP" \
        -framework AppKit -framework SwiftUI -framework ServiceManagement -framework ScreenCaptureKit -framework AVFoundation -framework Carbon -framework IOBluetooth -framework CoreAudio -framework AudioToolbox -framework IOKit -framework SceneKit \
        -o "$BUNDLE/Contents/MacOS/$APP" $SOURCES
    strip -x "$BUNDLE/Contents/MacOS/$APP" 2>/dev/null || true

    cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
    cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
    cp LICENSE "$BUNDLE/Contents/Resources/LICENSE"

    IDENTITY="${MACSHIFT_SIGN:-}"
    if [ -z "$IDENTITY" ]; then
        if security find-identity -p codesigning 2>/dev/null | grep -q "MacShift Local Signing"; then
            IDENTITY="MacShift Local Signing"
        else
            IDENTITY="-"
        fi
    fi
    echo "Signing with: $IDENTITY"
    codesign --force --options runtime --entitlements Resources/Luma.entitlements \
        --sign "$IDENTITY" "$BUNDLE"
    codesign --verify --strict --verbose=1 "$BUNDLE"
    lipo -archs "$BUNDLE/Contents/MacOS/$APP"
    echo "Built: $(pwd)/$BUNDLE"
}

case "${1:-release}" in
    icon) icon ;;
    test) tests ;;
    release) tests && release ;;
    *) echo "usage: $0 [release|test|icon]"; exit 1 ;;
esac
