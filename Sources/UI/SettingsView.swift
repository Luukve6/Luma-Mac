//
//  SettingsView.swift
//  MacShift
//
//  Native SwiftUI settings: sidebar + grouped forms, SF Symbols, system
//  materials. On macOS 26+ the sidebar and controls pick up Liquid Glass
//  automatically from the system — no custom styling is applied.
//

import SwiftUI
import AppKit

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, dock, windows, switcher, notchMirror, island, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .dock: "Dock"
        case .windows: "Windows"
        case .switcher: "Switcher"
        case .notchMirror: "Notch Mirror"
        case .island: "Notch Island"
        case .permissions: "Permissions"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .dock: "dock.rectangle"
        case .windows: "macwindow"
        case .switcher: "command"
        case .notchMirror: "camera"
        case .island: "capsule.fill"
        case .permissions: "hand.raised"
        case .about: "info.circle"
        }
    }
}

/// View state for the settings window. (Held in an ObservableObject rather
/// than @State: the @State macro plugin ships only with full Xcode, and
/// MacShift builds with the Command Line Tools alone.)
final class SettingsNavigation: ObservableObject {
    @Published var pane: SettingsPane? = .general
    @Published var launchAtLogin = LoginItem.isEnabled
    @Published var loginNeedsApproval = LoginItem.requiresApproval
    @Published var confirmReset = false
    @Published var diagnostics = ""

    func refreshLoginItem() {
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.requiresApproval
    }
}

struct SettingsView: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var permissions = PermissionMonitor.shared
    @ObservedObject var navigation: SettingsNavigation

    var body: some View {
        NavigationSplitView {
            List(SettingsPane.allCases, selection: $navigation.pane) { pane in
                Label(pane.title, systemImage: pane.symbol)
                    .badge(pane == .permissions && !permissions.accessibilityGranted ? Text("!") : nil)
                    .tag(pane)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
        } detail: {
            Group {
                switch navigation.pane ?? .general {
                case .general: GeneralPane(ui: navigation)
                case .dock: DockPane()
                case .windows: WindowsPane()
                case .switcher: SwitcherPane()
                case .notchMirror: NotchMirrorPane()
                case .island: IslandPane()
                case .permissions: PermissionsPane()
                case .about: AboutPane(ui: navigation)
                }
            }
            .formStyle(.grouped)
            .navigationTitle((navigation.pane ?? .general).title)
        }
        .frame(minWidth: 640, minHeight: 440)
    }
}

// MARK: - Shared pieces

private struct PermissionBanner: View {
    @ObservedObject var permissions = PermissionMonitor.shared

    var body: some View {
        if !permissions.accessibilityGranted {
            Section {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Accessibility permission required")
                            .font(.headline)
                        Text("This tweak is paused until MacShift is allowed under Privacy & Security → Accessibility.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Grant…") { permissions.requestAccessibility() }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

private struct Explanation: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - General

private struct GeneralPane: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var ui: SettingsNavigation

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { ui.launchAtLogin },
                    set: { newValue in
                        LoginItem.set(newValue)
                        ui.refreshLoginItem()
                    }))
                if ui.loginNeedsApproval {
                    HStack {
                        Explanation(text: "macOS needs your approval in Login Items.")
                        Spacer()
                        Button("Open Login Items…") { PermissionMonitor.shared.openLoginItemsSettings() }
                    }
                }
                Toggle("Show menu bar icon", isOn: $settings.showMenuBarIcon)
                if !settings.showMenuBarIcon {
                    Explanation(text: "MacShift keeps running. Open MacShift from Applications or Spotlight to return to these settings.")
                }
            }

            Section {
                Toggle("Pause all tweaks", isOn: $settings.pauseAll)
                Explanation(text: "Temporarily restores standard macOS behaviour without changing individual settings.")
            }

            Section {
                HStack {
                    Button("Reset Settings…") { ui.confirmReset = true }
                    Spacer()
                    Button("Quit MacShift") { NSApp.terminate(nil) }
                }
            }
        }
        .onAppear { ui.refreshLoginItem() }
        .confirmationDialog("Reset all MacShift settings?", isPresented: $ui.confirmReset) {
            Button("Reset", role: .destructive) { settings.resetToDefaults() }
        } message: {
            Text("All tweaks return to their default state. Permissions and the login item are not changed.")
        }
    }
}

// MARK: - Dock

private struct DockPane: View {
    @ObservedObject var settings = SettingsStore.shared

    var body: some View {
        Form {
            PermissionBanner()
            Section {
                Toggle("Click active app to minimize", isOn: $settings.dockClickToMinimize)
                Picker("When clicked", selection: $settings.dockClickAction) {
                    Text("Minimize active window").tag(DockClickAction.minimizeWindow)
                    Text("Hide app (⌘H)").tag(DockClickAction.hideApp)
                }
                .disabled(!settings.dockClickToMinimize)
                Toggle("Restore minimized window on click", isOn: $settings.dockRestoreOnClick)
            } footer: {
                Explanation(text: "Clicking the Dock icon of the app you're using minimizes its active window with the standard Genie effect. Clicking again brings back the window you minimized last. Other windows of the app are left alone. Right-click menus, ⌘/⌥-clicks, dragging and badges behave exactly as before.")
            }
        }
    }
}

// MARK: - Windows

private struct WindowsPane: View {
    @ObservedObject var settings = SettingsStore.shared

    var body: some View {
        Form {
            PermissionBanner()
            Section {
                Toggle("Windows-style maximize", isOn: $settings.maximizeEnabled)
                Picker("Click again when maximized", selection: $settings.maximizeSecondClick) {
                    Text("Full screen (hides menu bar and Dock)").tag(MaximizeSecondClick.fullscreen)
                    Text("Restore original size").tag(MaximizeSecondClick.restore)
                    Text("Do nothing").tag(MaximizeSecondClick.nothing)
                }
                .disabled(!settings.maximizeEnabled)
                Toggle("Animate resizing", isOn: $settings.maximizeAnimate)
                    .disabled(!settings.maximizeEnabled)
                Toggle("Option-click for full screen / original size", isOn: $settings.maximizeOptionForFullscreen)
                    .disabled(!settings.maximizeEnabled)
            } footer: {
                Explanation(text: "The green button fills the screen while keeping the menu bar and Dock visible, in the same Space. Clicking it again on a maximized window goes to real full screen (or restores, as chosen above); ⌥-click does the other one, so the original size is always one ⌥-click away. Hovering the green button still shows the macOS tiling menu. Windows that can't be resized keep their standard behaviour. Animation is skipped when \"Reduce motion\" is on in Accessibility settings, and for apps that resize too slowly to animate smoothly.")
            }
        }
    }
}

// MARK: - App Switcher

private struct SwitcherPane: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var permissions = PermissionMonitor.shared

    private var replacesCommandTab: Bool {
        settings.windowSwitcherEnabled && settings.windowSwitcherShortcut == .commandTab
    }

    var body: some View {
        Form {
            PermissionBanner()
            Section {
                Toggle("Window switcher with previews", isOn: $settings.windowSwitcherEnabled)
                Picker("Shortcut", selection: $settings.windowSwitcherShortcut) {
                    ForEach(WindowSwitcherShortcut.allCases) { Text($0.label).tag($0) }
                }
                .disabled(!settings.windowSwitcherEnabled)
                Toggle("Show window previews", isOn: $settings.windowSwitcherShowPreviews)
                    .disabled(!settings.windowSwitcherEnabled)
                if settings.windowSwitcherEnabled, settings.windowSwitcherShowPreviews, !permissions.screenRecordingGranted {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "rectangle.dashed.badge.record")
                            .foregroundStyle(.orange)
                        Explanation(text: "Previews need the Screen Recording permission. Until then the switcher shows app icons and window titles. macOS applies the permission after MacShift is reopened.")
                        Spacer()
                        Button("Grant…") { permissions.requestScreenRecording() }
                    }
                }
                Toggle("Include minimized windows", isOn: $settings.windowSwitcherIncludeMinimized)
                    .disabled(!settings.windowSwitcherEnabled)
                Toggle("Include apps without windows", isOn: $settings.windowSwitcherIncludeAppsWithoutWindows)
                    .disabled(!settings.windowSwitcherEnabled)
            } header: {
                Text("Window Switcher")
            } footer: {
                Explanation(text: "Like Alt+Tab on Windows: hold the modifier and press Tab to see every window on this Space, release to switch to the selected window. A quick tap goes back to the previous window. While open: Tab / ⇧Tab or arrows to move, Esc to cancel, Q quits the app, W closes the window, H hides. Click a preview to switch to it, or its red ✕ to close it.")
            }

            Section {
                Toggle("Restore minimized windows on ⌘⇥", isOn: $settings.switcherRestoreEnabled)
                    .disabled(replacesCommandTab)
                Toggle("Restore only when no visible windows remain", isOn: $settings.switcherOnlyWhenNoVisibleWindows)
                    .disabled(!settings.switcherRestoreEnabled || replacesCommandTab)
            } header: {
                Text("Native App Switcher")
            } footer: {
                Explanation(text: replacesCommandTab
                    ? "Not used while the window switcher replaces ⌘⇥: it brings back exactly the window you pick."
                    : "The native app switcher is not replaced. When you switch to an app that only has minimized windows, MacShift brings back the one you minimized last and gives it focus. When the app has no window at all, MacShift asks it to open one, like clicking its Dock icon. A window you just minimized from the Dock is never reopened.")
            }
        }
        .onAppear { permissions.refresh() }
    }
}

// MARK: - Notch Mirror

/// Records one shortcut: the next key pressed with ⌘, ⌥ or ⌃.
final class ShortcutRecorder: ObservableObject {
    @Published var isRecording = false
    private var monitor: Any?

    func start(onRecord: @escaping (Int, NSEvent.ModifierFlags, String) -> Void, onClear: @escaping () -> Void) {
        stop()
        isRecording = true
        NotchMirrorController.shared.suspendHotKey()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            switch Int(event.keyCode) {
            case 53: self?.stop()                                // Esc: cancel
            case 51, 117: onClear(); self?.stop()               // ⌫ / ⌦: no shortcut
            default:
                guard !mods.intersection([.command, .option, .control]).isEmpty else { return nil }
                let label = GlobalHotKey.label(keyCode: Int(event.keyCode), characters: event.charactersIgnoringModifiers, modifiers: mods)
                onRecord(Int(event.keyCode), mods, label)
                self?.stop()
            }
            return nil
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if isRecording {
            isRecording = false
            NotchMirrorController.shared.apply()   // re-register the shortcut
        }
    }
}

private struct NotchMirrorPane: View {
    @ObservedObject var settings = SettingsStore.shared
    @StateObject private var recorder = ShortcutRecorder()

    var body: some View {
        Form {
            Section {
                Toggle("Enable Notch Mirror", isOn: $settings.notchMirrorEnabled)
                Toggle("Show camera icon in menu bar", isOn: $settings.notchMirrorShowIcon)
                    .disabled(!settings.notchMirrorEnabled)
                Toggle("Mirror the image", isOn: $settings.notchMirrorMirrored)
                    .disabled(!settings.notchMirrorEnabled)
            } footer: {
                Explanation(text: "Click the camera icon in the menu bar: the notch grows into an island with a live mirror of your FaceTime camera. Press Space to take a photo (saved to your Pictures folder). Close it by clicking the icon again, clicking anywhere else, or pressing Esc. The camera is on only while the mirror is open; nothing is recorded or stored.")
            }

            Section {
                LabeledContent("Size") {
                    HStack {
                        Slider(value: $settings.notchMirrorSize, in: 0.75...1.5, step: 0.05)
                        Text("\(Int((320 * settings.notchMirrorSize).rounded())) × \(Int((240 * settings.notchMirrorSize).rounded()))")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
                    }
                }
                LabeledContent("Animation speed") {
                    HStack {
                        Slider(value: $settings.notchMirrorSpeed, in: 0.5...2.0, step: 0.1)
                        Text(String(format: "%.1f×", settings.notchMirrorSpeed))
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
                    }
                }
                LabeledContent("Shortcut") {
                    HStack {
                        Button(recorder.isRecording ? "Press a shortcut…" : (settings.notchMirrorHotKeyLabel.isEmpty ? "Record Shortcut" : settings.notchMirrorHotKeyLabel)) {
                            if recorder.isRecording { recorder.stop(); return }
                            recorder.start { code, mods, label in
                                settings.notchMirrorHotKeyModifiers = Int(mods.rawValue)
                                settings.notchMirrorHotKeyLabel = label
                                settings.notchMirrorHotKeyCode = code
                            } onClear: {
                                settings.notchMirrorHotKeyCode = -1
                                settings.notchMirrorHotKeyLabel = ""
                            }
                        }
                        if !settings.notchMirrorHotKeyLabel.isEmpty, !recorder.isRecording {
                            Button("Clear") {
                                settings.notchMirrorHotKeyCode = -1
                                settings.notchMirrorHotKeyLabel = ""
                            }
                        }
                    }
                }
            } footer: {
                Explanation(text: "Shortcut: press a key together with ⌘, ⌥ or ⌃. Esc cancels, ⌫ removes the shortcut.")
            }
            .disabled(!settings.notchMirrorEnabled)

            Section {
                HStack {
                    Button("Open Mirror") { NotchMirrorController.shared.open() }
                        .disabled(!settings.notchMirrorEnabled)
                    Spacer()
                    Button("Camera Privacy Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            } footer: {
                Explanation(text: "Works alongside Alcove: Notch Mirror has no window and claims nothing while closed. While open it uses the highest window level, but Alcove can still draw over it when Alcove shows something itself. Without a built-in display (lid closed), the island opens under the top edge of the main screen.")
            }
        }
        .onDisappear { recorder.stop() }
    }
}

// MARK: - Notch Island

private struct IslandPane: View {
    @ObservedObject var settings = SettingsStore.shared

    var body: some View {
        Form {
            Section {
                Toggle("Always show the notch", isOn: $settings.islandAlwaysNotch)
            } footer: {
                Explanation(text: "Keeps a black notch at the top of the screen, also on Macs and displays without a real notch, so the island always has a place to grow from. Point at it while Spotify is paused to open the player.")
            }
            Section {
                Toggle("Spotify in the notch", isOn: $settings.islandMusic)
                Toggle("Album art", isOn: $settings.islandArtwork)
                    .disabled(!settings.islandMusic)
            } footer: {
                Explanation(text: "While Spotify plays, the cover and a small waveform sit around the notch. Click it for the player: progress, shuffle, previous, play/pause, next and the audio output. Album art is downloaded from Spotify's image server, one small picture per song. macOS asks once whether MacShift may control Spotify.")
            }
            Section {
                Toggle("AirPods animation", isOn: $settings.islandAirPods)
                Toggle("Unlock animation", isOn: $settings.islandUnlock)
            } footer: {
                Explanation(text: "AirPods: the island shows your AirPods and their battery when they connect (macOS asks once for Bluetooth). Unlock: a lock opens in the notch right after you unlock the Mac. The lock screen itself can't show the island: that needs private macOS APIs.")
            }
            Section {
                Explanation(text: "Quit Alcove (or another notch app) to use the island: such apps draw in a private layer above every window, so two islands would overlap. While Notch Mirror is open, the island steps aside.")
            }
        }
    }
}

// MARK: - Permissions

private struct PermissionsPane: View {
    @ObservedObject var permissions = PermissionMonitor.shared

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if permissions.accessibilityGranted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") { permissions.requestAccessibility() }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Accessibility")
                        Explanation(text: "Needed to recognise Dock icons and window buttons, and to minimize, restore and resize other apps' windows.")
                    }
                }
                Button("Open Privacy & Security Settings…") { permissions.openAccessibilitySettings() }
            } footer: {
                Explanation(text: "If Accessibility is turned off, all tweaks stop safely and macOS behaves as standard.")
            }

            Section {
                LabeledContent {
                    if permissions.screenRecordingGranted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Grant Access…") { permissions.requestScreenRecording() }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Screen Recording (optional)")
                        Explanation(text: "Only for window previews in the window switcher. Windows are captured at thumbnail size while the switcher is open, kept in memory only, and discarded when it closes.")
                    }
                }
            } footer: {
                Explanation(text: "MacShift needs nothing else: no Input Monitoring, no network access. Nothing ever leaves your Mac.")
            }
        }
        .onAppear { permissions.refresh() }
    }
}

// MARK: - About

private struct AboutPane: View {
    @ObservedObject var ui: SettingsNavigation

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MacShift").font(.title2.weight(.semibold))
                        Text("Version \(AppInfo.version) (\(AppInfo.build))")
                            .foregroundStyle(.secondary)
                        Label(AppInfo.isNativeAppleSilicon ? "Native Apple Silicon" : AppInfo.architecture,
                              systemImage: AppInfo.isNativeAppleSilicon ? "cpu" : "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Licenses & Credits") {
                Explanation(text: "MacShift is MIT licensed.\nDock click handling is derived from WinDock — © 2026 L2M Group Ltd., MIT License.\n⌘⇥ restore and Dock hit-testing ideas from mac-command-reopen — © 2025 Chen, MIT License.\nFull license texts are included in the app bundle (Contents/Resources/LICENSE).")
            }
            Section("Diagnostics") {
                Text(ui.diagnostics)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                HStack {
                    Button("Refresh") { ui.diagnostics = TweakManager.shared.diagnostics() }
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(ui.diagnostics, forType: .string)
                    }
                }
            }
        }
        .onAppear { ui.diagnostics = TweakManager.shared.diagnostics() }
    }
}
