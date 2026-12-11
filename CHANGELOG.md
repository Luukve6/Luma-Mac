# Changelog

## 2.0.0 — 2026-12-11 — Luma Tools

### Changed
- MacShift is now **Luma Tools** ("Your Mac, refined.", LVE Media): new app icon and menu bar glyph, `Luma.app`, new names in every window, menu and text. Bundle identifier, signing identity, settings and permissions are unchanged.
- The notch is one state machine (`NotchStateManager`) with priorities: lock > volume/brightness HUD > message > unlock > selfie > AirPods/charging > player > music > idle. Temporary activities return to the state underneath.
- One animation system: every change morphs the same notch surface from where it is on screen (interruptible springs, response ~0.38 s, damping 0.88–0.95; Reduce Motion → short fades). Content cross-fades with a light blur while the shape changes.
- Notch Mirror is now **Selfie** and opens inside the notch from any state.

### Added
- **Notch settings page**: compact, expanded, HUD and selfie sizes, corner radius, padding, artwork and icon size; open/close/transition/hover speeds, spring intensity, hover delays, HUD duration; behaviour toggles; sounds. Reset per category and Reset All; changes apply live.
- **Apple Music** next to Spotify (one `MediaController`); repeat button; buttons a player can't do are hidden.
- **Volume HUD** and **brightness HUD** in the notch for the hardware keys (⌥⇧ for fine steps). Outputs without volume control and displays without brightness control keep the system's behaviour.
- **Lock screen activity**: a closed lock shows in the notch on the lock screen and opens when you unlock (real session state, not timers). The camera always stops on lock.
- **Charging** activity when power is connected.
- **Sound effects** (lock, unlock, photo, volume) from macOS's own sounds, with settings per sound and a volume.
- Launch at login is on by default for new installs of Luma (toggle under General and Notch).
- Hover backgrounds and press feedback on every player control; sliders thicken while dragging.
- Compact music view adapts to the free menu bar space around the notch (narrower, waveform only, or a strip under the menu bar).
- Selfie messages in the notch: "No camera available", "Camera access denied", "Camera unavailable", "Unable to capture photo". External and Continuity cameras are found automatically.

### Notes
- Private macOS calls are isolated in `Sources/Compat/PrivateSystemAPIs.swift` (DisplayServices brightness, a lock-screen window space), each with a fallback.
- Browsers, YouTube and Podcasts can't be shown: macOS 15.4+ blocks MediaRemote for apps outside Apple, and the known workaround injects code into a system process.

## 1.6.6 — 2026-12-11

### Added
- "Always show the notch" (Notch Island, on by default): a black notch stays at the top of the screen when there is nothing to show — over the real notch, or as a virtual one on Macs and displays without (for example a closed MacBook on external screens). Pointing at it while a song is paused opens the player.

### Changed
- Volume row as Alcove draws it: small speaker left, bar x 56–286 centred 176 pt down, loud speaker right (both step the volume by 1/16); the output button gets a 48 × 46 pt dark tile while the row shows.
- Shuffle as Alcove: grey icon with a dot under it while shuffle is on.

## 1.6.5 — 2026-12-11

### Changed
- Volume bar is as long as the progress bar (x 53–287); the output icon left of it is gone.

### Fixed
- Shuffle: Spotify ignores `set shuffling` from AppleScript, so the button now presses Spotify's own Playback ▸ Shuffle menu item through Accessibility (AppleScript remains the fallback without it).

## 1.6.4 — 2026-12-11

### Added
- Notch Island volume: clicking the output button in the open player grows the island by a row with a volume bar across it (system output volume via Core Audio, grey fill at the current level, white while it changes — also with the volume keys). The output's icon sits left of the bar (AirPods when those play) and picks the output. The output button shows the device in use.
- Cover flips in (Y axis) when the song changes; on pause it shrinks back and turns grey, then returns when playing again.

## 1.6.3 — 2026-12-11

### Fixed
- Open player layout matches Alcove point for point (checked against a screen capture of Alcove, within 1–2 px at 2×): every element now has a fixed position instead of stacks that pushed the content 15–25 pt down. Title 15 pt medium, artist 13 pt grey, cover 56 pt with 12 pt corners, times 10 pt, 6 pt bar from x 53 to 287 with Alcove's grey fill and dark track, controls at Alcove's centres and glyph sizes.

## 1.6.2 — 2026-12-11

### Changed
- Notch Island states measured from Alcove on a 13" MacBook Air:
  - Spotify activity 253 × 33 pt (notch + 74 wide, 1 pt taller), 12 pt corners, 6 pt fillets; 20 pt cover 7 pt from the left, 16 × 10 pt waveform 9.5 pt from the right.
  - AirPods: same size; AirPods icon (~13.5 pt) turning in 3D on the left, a 17 pt battery ring (3 pt, #77DB89, red at 20% or less) on the right, no percentage.
  - Unlock lock uses the same size.
- New song while the activity shows: the island pulls in with its content blurred, then springs back (as Alcove does).
- Soft shadow under the open player.

### Notes
- Alcove's lock animation runs on the lock screen itself, which no app can record or draw on without private APIs; MacShift's lock opens right after unlocking instead.

## 1.6.1 — 2026-12-11

### Changed
- Notch Island player now uses Alcove's measurements: 345 × 175 pt, 36 pt corners; cover 56 pt at 18/18, titles 14/13 pt, 6 pt progress bar, controls 65.5 pt apart.
- Hovering the Spotify activity opens the player (after 0.12 s); moving the pointer off it closes it again (after 0.35 s). Clicking still works. The pointer is only watched while the player is open.

## 1.6.0 — 2026-12-11

### Added
- **Notch Island** (new settings pane), built on public APIs only:
  - **Spotify**: while a song plays, its cover and a waveform in the cover's color sit around the notch. Click for the player: title and artist, progress (click to seek), shuffle, previous, play/pause, next, and an audio output menu. Data comes from Spotify's own notifications and AppleScript (asks once for Automation permission); covers are downloaded from Spotify's image server. A paused song disappears after 5 seconds.
  - **AirPods**: when AirPods or Beats connect, the island pops out with their icon and battery level (IOBluetooth connect notifications; levels from `system_profiler`).
  - **Unlock**: a lock opens in the notch right after you unlock the Mac (`com.apple.screenIsUnlocked`).
- The waveform runs in Core Animation: 0.0% CPU for MacShift while music plays (measured).
- While Notch Mirror is open, the island steps aside.

### Known limits
- Only Spotify: the system-wide Now Playing API (MediaRemote) is private.
- Nothing on the lock screen: drawing there needs private window-server calls (Alcove uses `CGSSpaceCreate` / `CGSSpaceSetAbsoluteLevel`).
- Run it without Alcove: Alcove draws in a private layer above every window, so both islands would overlap.

## 1.5.1 — 2026-12-11

### Added
- Notch Mirror: press **Space** while the mirror is open to take a photo. It is saved as JPEG in your Pictures folder (`~/Pictures/Notch Mirror <date> at <time>.jpg`), mirrored like the view, with a short flash and a "Photo saved to Pictures" message in the island. While the mirror is open, Space and Esc go to the mirror, not to the app in front.

### Fixed
- Clicking the camera icon while the mirror was open closed it and reopened it right away (the press closed it, the release toggled it open again). The icon now toggles cleanly.

### Changed
- Slower, smoother closing animation: the image fades and sinks away, the island draws up into a pill and narrows back into the notch on overlapping critically damped springs (about 0.85 s at speed 1×). The camera stops once the image has faded, so no black frame shows.
- The island uses the highest window level. Alcove still draws over it: Alcove's own windows sit in a layer that public APIs can't reach or hide, so full precedence over Alcove isn't possible without private APIs.

## 1.5.0 — 2026-12-11

### Added
- **Notch Mirror**: a separate camera icon in the menu bar. Click it and the notch grows into a black island (wider first, then taller, on springs) with a live, mirrored view of the FaceTime camera. Click the icon again, click anywhere else or press Esc to close: the island collapses back into the notch and the camera stops.
- Settings pane **Notch Mirror**: enable, show camera icon, mirror the image, size (75–150%), animation speed, optional global shortcut (recorded in the pane).
- Camera access (`com.apple.security.device.camera`, `NSCameraUsageDescription`). The camera runs only while the mirror is open; frames go straight to the screen and are never recorded or stored.
- Works next to Alcove: no window, no hover detection and nothing running while closed; while open the island is drawn one window level above Alcove's.
- Independent of the tweaks: Notch Mirror is not stopped by *Pause all tweaks* or missing Accessibility, and does not affect them.
- Without a built-in display (lid closed) the island opens under the top edge of the main screen.

## 1.4.0 — 2026-12-10

### Changed
- Green button on a window that is already maximized now goes to **native full screen** (own Space, menu bar and Dock hidden) instead of restoring. Leaving full screen brings the window back maximized.
- ⌥-click on a maximized window restores its original size, so that is always one click away. ⌥-click on a normal window still goes full screen.
- Setting **Windows → Click again when maximized**: Full screen (default) / Restore original size / Do nothing. Replaces "Restore original window size on second click".

## 1.3.0 — 2026-12-06

### Added
- **Window switcher with previews** (optional, off by default): Alt+Tab-style switching between *windows*. Hold ⌘ (or ⌥, configurable) and press Tab to get a grid of every window on the current Space, plus minimized windows, hidden apps and apps without windows (each optional). Release to switch to the selected window; a quick tap goes straight back to the previous window without showing the grid. Tab / ⇧Tab / arrows / ` move, Esc cancels, Q quits the app, W closes the window, H hides (letters only while the modifier is held); click a preview to switch, or the small red ✕ that appears on hover to close that window (quits an app without windows).
- Live previews through ScreenCaptureKit when the optional **Screen Recording** permission is granted; otherwise app icons and window titles. Captures are thumbnail-sized, taken only while the switcher is open, and discarded when it closes.
- Many windows: previews shrink (down to 55%) so every window fits on screen without scrolling. Every preview has the same size; the selection is shown only as a blue border, so nothing moves or resizes while you press Tab.
- Permissions pane shows the Screen Recording status; Diagnostics lists it.

### Fixed
- Native ⌘⇥ to an app that has no window at all (e.g. WhatsApp after closing its window) activated the app with nothing on screen. MacShift now sends the same reopen request as a Dock click, so the app shows its window. Finder is excluded (switching to Finder is how you reach the desktop).

### Changed
- "App Switcher" settings pane is now "Switcher" (window switcher + native ⌘⇥ restore). ⌘⇥ restore is turned off automatically while the window switcher replaces ⌘⇥.


## 1.2.0 — 2026-12-06

### Changed
- Menu bar icon is now a simplified MacShift logo (vector template glyph: outlined back window, solid front window with the shift arrow cut out; a bar instead of the arrow when paused).
- Smoother maximize animation: synced to the display refresh (display link), first step immediately on click, position and size sent concurrently so the app renders both in one pass, and sine ease-in-out (0.28 s) for the most even step sizes. Measured on TextEdit: 18–19 frames, no edge moving backwards, typical step 16 ms. The window grows from where it is, with position and size changing together. (A two-phase slide-then-grow variant was tried and dropped: moving to the corner first looked unnatural.)

### Fixed
- The green button of MacShift's own Settings window now maximizes too (handled in-process with AppKit's native animated resize).

## 1.1.0 — 2026-12-06

### Added
- Animated maximize and restore: the window visibly grows to fill the screen and shrinks back (~0.2 s, ease-out). New setting **Windows → Animate resizing** (on by default).
- Respects **Reduce motion** in Accessibility settings, and skips straight to the end for apps that resize too slowly to animate smoothly.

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

### Fixed during live testing on macOS 27.2
- Green button: the Dock, the screenshot service and notch utilities keep transparent full-screen windows above all apps. The pre-filter now looks for the frontmost *normal* window and lets the system-wide AX hit test decide what is really under the pointer.
- Minimized windows report subrole `AXDialog` on macOS 27, so they were not counted as minimized. Any minimized window now counts.
- Multi-window Dock toggle: the second click restores the window MacShift just minimized instead of minimizing the next one.
- ⌘⇥ detection: the activation notification arrives ~0.8 s after ⌘ is released; the window is now 1.5 s, with the extra requirement that no key was typed after ⌘ was released (excludes Spotlight).
- Builds are signed with a stable local identity, so the Accessibility grant survives rebuilds.

### Changed compared to WinDock 1.1.0
- Dock minimize acts after mouse-up (WinDock: 0.15 s after mouse-down). The Dock sends its reopen event on mouse-up; minimizing earlier let AppKit restore the window again immediately.
- Restores happen at mouse-down, so the app's own reopen handling does not restore a second window.
- Minimizes one window instead of every window of the app.
- Ignores modifier clicks, drags and long presses.
- Sub-settings no longer rewrite Dock preferences or restart the Dock (`killall Dock`).
- Removed: Sparkle auto-updater and appcast, Apple Events entitlement, `/tmp` log file writes on every activation, "auto-hide previous app on switch".
- Native arm64 build (WinDock built x86_64 only, which ran under Rosetta on Apple Silicon).
