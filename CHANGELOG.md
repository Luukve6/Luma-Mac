# Changelog

## 1.0.0 — 2026-12-06

First release of MacShift as an independent project.

### Added
- **Dock click to minimize** — minimizes only the active window; restores the most recently minimized window on the next click; optional "hide app" mode (WinDock's original behaviour).
- **Restore on ⌘⇥** — restores and focuses the last minimized window when the native app switcher activates an app that has no visible windows.
- **Windows-style maximize** — green button fills the visible screen area without a fullscreen Space; second click restores; ⌥-click enters native fullscreen.
- Native SwiftUI settings window (General, Dock, Windows, App Switcher, Permissions, About) with local diagnostics.
- Optional menu bar icon; reopening the app always shows Settings; single-instance guard.
- Launch at login via `SMAppService`.
- Accessibility permission monitoring: tweaks stop safely when the permission is revoked and resume when it is granted.
- App icon generated locally (`Scripts/make_icon.swift`).
- Reproducible `build.sh` (Command Line Tools only), logic test runner, `Scripts/install.sh`.

### Changed compared to WinDock 1.1.0
- Dock minimize acts after mouse-up (WinDock: 0.15 s after mouse-down). The Dock sends its reopen event on mouse-up; minimizing earlier let AppKit restore the window again immediately.
- Restores happen at mouse-down, so the app's own reopen handling does not restore a second window.
- Minimizes one window instead of every window of the app.
- Ignores modifier clicks, drags and long presses.
- Sub-settings no longer rewrite Dock preferences or restart the Dock (`killall Dock`).
- Removed: Sparkle auto-updater and appcast, Apple Events entitlement, `/tmp` log file writes on every activation, "auto-hide previous app on switch".
- Native arm64 build (WinDock built x86_64 only, which ran under Rosetta on Apple Silicon).
