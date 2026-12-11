<p align="center"><img src="docs/icon.png" width="128" alt="Luma icon"></p>

<h1 align="center">Luma Tools</h1>

<p align="center"><b>Your Mac, refined.</b><br>A small, native macOS utility for windows and the notch, by LVE Media.<br>
No subscriptions, no telemetry, no dependencies.</p>

> Luma Tools was called Luma up to version 1.6.6. The bundle identifier (`nl.macshift.app`) is unchanged, so settings and permissions carry over.

## Tweaks 01

| Tweak | What it does |
|---|---|
| **Dock click to minimize** | Clicking the Dock icon of the app you are using minimizes its *active* window (Genie effect kept). Clicking again restores the window you minimized last. |
| **Restore on ⌘⇥** | The native app switcher stays untouched. When you switch to an app whose windows are all minimized, its most recently minimized window is restored and focused. |
| **Window switcher** (optional) | Alt+Tab-style: ⌘⇥ (or ⌥⇥) shows a grid of window previews; release to switch to that *window*. Previews need the optional Screen Recording permission; without it, icons and titles. |
| **Selfie** | Separate camera icon in the menu bar: the notch morphs into a live camera mirror (built-in, external or Continuity camera). Space takes a photo (saved to ~/Pictures). Closes on a second click, a click elsewhere or Esc; the camera runs only while it is open and stops on lock. |
| **Notch** | One state machine for the notch: Spotify / Apple Music as a live activity with a full player, volume and brightness HUDs in place of the system's, a lock on the lock screen that opens when you unlock, AirPods and charging. Every size, speed and behaviour is adjustable under Notch. |
| **Windows-style maximize** | The green button fills the screen's visible area (menu bar and Dock stay, same Space). A second click goes to native full screen (menu bar and Dock hidden); ⌥-click on a maximized window restores the original frame. |

Every tweak can be switched on or off on its own, and **Pause all tweaks** restores standard macOS behaviour in one click.

## Requirements

- macOS 14 or later, Apple Silicon (built and tested on macOS 27.2, MacBook Air M5)
- **Accessibility** permission (System Settings → Privacy & Security → Accessibility).
- Optional: **Screen Recording**, only for window previews in the window switcher.

## Build

Only the Xcode Command Line Tools are needed (`xcode-select --install`).

```bash
./build.sh          # runs the logic tests, then builds build/Luma.app (arm64, -O, signed)
./build.sh test     # logic tests only
./build.sh icon     # regenerate Resources/AppIcon.icns from Scripts/make_icon.swift
```

Signing: `MACSHIFT_SIGN="<identity>" ./build.sh` signs with a specific identity; otherwise a keychain identity called *MacShift Local Signing* (name kept so existing permissions stay valid) is used if present, else ad-hoc. With ad-hoc signing macOS treats each rebuild as a new app, so the Accessibility grant must be renewed after reinstalling.

## Install

```bash
./Scripts/install.sh
```

Quits WinDock / Click2Minimize if running, moves existing copies to `~/Luma-backup/<date>/`, installs `build/Luma.app` into `/Applications` and launches it.

## Project layout

```
Sources/
  Core/              AppDelegate, TweakManager (lifecycle), Tweak protocol, WindowLedger
  Dock/              DockClickTweak + pure DockClickPlanner
  AppSwitcher/       AppSwitcherTweak + pure SwitcherRestorePlanner
  WindowManagement/  MaximizeTweak (event tap) + pure MaximizePlanner
  Island/            notch island: controller, view, Spotify bridge, AirPods monitor, audio outputs, pure IslandGeometry
  NotchMirror/       camera mirror in the notch: controller, island panel, AVFoundation preview, hotkey, pure NotchLayout
  WindowSwitcher/    WindowSwitcherTweak (keyboard tap), catalog, ScreenCaptureKit thumbnails, panel + pure planner
  Permissions/       PermissionMonitor (Accessibility, revocation handling)
  Settings/          SettingsStore (single source of truth, UserDefaults)
  UI/                SwiftUI settings window, menu bar
  Utilities/         AX wrappers, geometry, logging, app info
Resources/           Info.plist, entitlements, AppIcon.icns
Tests/               dependency-free logic test runner
Scripts/             icon generator, installer
docs/                user guide
```

### Adding a tweak

1. Implement `Tweak` (`isWanted`, `apply`, `start`, `stop`). `stop()` must remove every observer, monitor and tap.
2. Add its settings to `SettingsStore`.
3. Append it to `TweakManager.tweaks`. The manager starts/stops it based on settings, global pause and permissions.

## How it works (and what it deliberately does not do)

- Public APIs only: Accessibility (`AXUIElement`), `NSWorkspace` notifications, `NSEvent` global monitors, `CGEventTap`, ScreenCaptureKit, AVFoundation (Notch Mirror), Carbon `RegisterEventHotKey` (Notch Mirror shortcut).
- No private APIs, no code injection, no root, no changes to the Dock process or its preferences, SIP and Gatekeeper untouched.
- Event-driven: nothing polls, no timers run while idle.
- The event tap (maximize only) listens to left mouse down/up, rejects nearly every click with a cheap window-list check, and consumes only clicks AX positively identifies as a green window button. It runs on its own thread and is removed immediately if the tweak is turned off or Accessibility is revoked. If Luma quits or crashes, the tap disappears with the process.
- The window switcher's keyboard tap (only when enabled) swallows ⌘⇥ / ⌥⇥ before the Dock's switcher sees it, and while the switcher is open swallows the keys it uses. When closed it ignores every key except Tab.

See [docs/USER_GUIDE.md](docs/USER_GUIDE.md) for usage and [CHANGELOG.md](CHANGELOG.md) for history.

## License

MIT — see [LICENSE](LICENSE), which also contains the licenses of WinDock (© 2026 L2M Group Ltd.) and mac-command-reopen (© 2025 Chen).
