//
//  SettingsView.swift
//  Luma
//
//  Native SwiftUI settings: sidebar + grouped forms, SF Symbols, system
//  materials. On macOS 26+ the sidebar and controls pick up Liquid Glass
//  automatically from the system — no custom styling is applied.
//

import SwiftUI
import AppKit

enum SettingsPane: String, CaseIterable, Identifiable {
    case general, island, notchMirror, dock, windows, switcher, permissions, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .dock: "Dock"
        case .windows: "Windows"
        case .switcher: "Switcher"
        case .notchMirror: "Selfie"
        case .island: "Notch"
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
/// Luma builds with the Command Line Tools alone.)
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
                case .island: IslandPane(ui: navigation)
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
                        Text("This tweak is paused until Luma is allowed under Privacy & Security → Accessibility.")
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
                    Explanation(text: "Luma keeps running. Open Luma from Applications or Spotlight to return to these settings.")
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
                    Button("Quit Luma") { NSApp.terminate(nil) }
                }
            }
        }
        .onAppear { ui.refreshLoginItem() }
        .confirmationDialog("Reset all Luma settings?", isPresented: $ui.confirmReset) {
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
                        Explanation(text: "Previews need the Screen Recording permission. Until then the switcher shows app icons and window titles. macOS applies the permission after Luma is reopened.")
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
                    : "The native app switcher is not replaced. When you switch to an app that only has minimized windows, Luma brings back the one you minimized last and gives it focus. When the app has no window at all, Luma asks it to open one, like clicking its Dock icon. A window you just minimized from the Dock is never reopened.")
            }
        }
        .onAppear { permissions.refresh() }
    }
}

// MARK: - Selfie

/// Records one shortcut: the next key pressed with ⌘, ⌥ or ⌃.
final class ShortcutRecorder: ObservableObject {
    @Published var isRecording = false
    private var monitor: Any?

    func start(onRecord: @escaping (Int, NSEvent.ModifierFlags, String) -> Void, onClear: @escaping () -> Void) {
        stop()
        isRecording = true
        SelfieController.shared.suspendHotKey()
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
            SelfieController.shared.apply()   // re-register the shortcut
        }
    }
}

private struct NotchMirrorPane: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var notch = NotchSettings.shared
    @StateObject private var recorder = ShortcutRecorder()

    var body: some View {
        Form {
            Section {
                Toggle("Enable Selfie", isOn: $settings.notchMirrorEnabled)
                Toggle("Show camera icon in menu bar", isOn: $settings.notchMirrorShowIcon)
                    .disabled(!settings.notchMirrorEnabled)
                Toggle("Mirror the image", isOn: notch.binding(.mirroredPreview))
                    .disabled(!settings.notchMirrorEnabled)
            } footer: {
                Explanation(text: "Click the camera icon in the menu bar: the notch grows into a live mirror of your camera, straight from whatever it shows. Press Space to take a photo (saved to your Pictures folder). Close it by clicking the icon again, clicking anywhere else, or pressing Esc. The camera is on only while the selfie is open and stops when you lock the Mac; nothing is recorded. Sizes are under Notch.")
            }

            Section {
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
                    Button("Open Selfie") { SelfieController.shared.open() }
                        .disabled(!settings.notchMirrorEnabled)
                    Spacer()
                    Button("Camera Privacy Settings…") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
        }
        .onDisappear { recorder.stop() }
    }
}

// MARK: - Notch

extension NotchSettings {
    func binding(_ key: Key) -> Binding<Double> {
        Binding(get: { self[key] }, set: { self[key] = $0 })
    }
    func binding(_ toggle: Toggle) -> Binding<Bool> {
        Binding(get: { self[toggle] }, set: { self[toggle] = $0 })
    }
}

private struct SettingSlider: View {
    @ObservedObject var notch = NotchSettings.shared
    let key: NotchSettings.Key
    let title: String
    var unit = "pt"

    var body: some View {
        let range = key.range
        LabeledContent(title) {
            HStack {
                Slider(value: notch.binding(key), in: range.min...range.max, step: range.step)
                Text(label(notch[key]))
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
            }
        }
    }

    private func label(_ v: Double) -> String {
        switch unit {
        case "×": String(format: "%.2f×", v)
        case "s": String(format: "%.2f s", v)
        case "%": "\(Int((v * 100).rounded())) %"
        default: v == v.rounded() ? "\(Int(v)) pt" : String(format: "%.1f pt", v)
        }
    }
}

private struct ResetRow: View {
    @ObservedObject var notch = NotchSettings.shared
    let category: NotchSettings.Category
    var body: some View {
        HStack {
            Spacer()
            Button("Reset to Defaults") { notch.reset(category) }
                .controlSize(.small)
        }
    }
}

private struct IslandPane: View {
    @ObservedObject var settings = SettingsStore.shared
    @ObservedObject var notch = NotchSettings.shared
    @ObservedObject var ui: SettingsNavigation

    var body: some View {
        Form {
            Section("Appearance") {
                SettingSlider(key: .compactWing, title: "Compact notch width (each side)")
                SettingSlider(key: .compactHeightExtra, title: "Compact notch height (extra)")
                SettingSlider(key: .expandedWidth, title: "Expanded notch width")
                SettingSlider(key: .expandedHeight, title: "Expanded notch height")
                SettingSlider(key: .cornerRadius, title: "Corner radius")
                SettingSlider(key: .contentPadding, title: "Content padding")
                SettingSlider(key: .artworkSize, title: "Media artwork size")
                SettingSlider(key: .iconSize, title: "Notch icon size")
                SettingSlider(key: .hudWing, title: "HUD width (each side)")
                ResetRow(category: .appearance)
            }
            Section("Selfie") {
                SettingSlider(key: .selfieWidth, title: "Selfie width")
                SettingSlider(key: .selfieHeight, title: "Selfie height")
                SettingSlider(key: .selfiePreviewInset, title: "Camera preview inset")
                Toggle("Mirrored camera preview", isOn: notch.binding(.mirroredPreview))
                Toggle("Photo capture feedback (flash)", isOn: notch.binding(.photoFeedback))
                ResetRow(category: .selfie)
            }
            Section("Animations") {
                SettingSlider(key: .openSpeed, title: "Opening speed", unit: "×")
                SettingSlider(key: .closeSpeed, title: "Closing speed", unit: "×")
                SettingSlider(key: .transitionSpeed, title: "Module transition speed", unit: "×")
                SettingSlider(key: .springIntensity, title: "Spring intensity", unit: "%")
                SettingSlider(key: .hoverSpeed, title: "Hover animation speed", unit: "×")
                SettingSlider(key: .hoverOpenDelay, title: "Hover opening delay", unit: "s")
                SettingSlider(key: .hoverCloseDelay, title: "Hover closing delay", unit: "s")
                SettingSlider(key: .hudDuration, title: "HUD display duration", unit: "s")
                ResetRow(category: .animations)
            }
            Section {
                Toggle("Always show the notch", isOn: $settings.islandAlwaysNotch)
                Toggle("Open notch on hover", isOn: notch.binding(.openOnHover))
                Toggle("Close notch when cursor leaves", isOn: notch.binding(.closeOnLeave))
                Toggle("Show media activity", isOn: $settings.islandMusic)
                Toggle("Album art", isOn: $settings.islandArtwork).disabled(!settings.islandMusic)
                Toggle("Show volume HUD", isOn: notch.binding(.showVolumeHUD))
                Toggle("Show brightness HUD", isOn: notch.binding(.showBrightnessHUD))
                Toggle("Show lockscreen activity", isOn: notch.binding(.showOnLockScreen))
                Toggle("Unlock animation", isOn: $settings.islandUnlock)
                Toggle("AirPods animation", isOn: $settings.islandAirPods)
                Toggle("Charging animation", isOn: notch.binding(.showCharging))
                Toggle("Launch at login", isOn: Binding(
                    get: { ui.launchAtLogin },
                    set: { _ = LoginItem.set($0); ui.refreshLoginItem() }))
            } header: {
                Text("Behavior")
            } footer: {
                Explanation(text: "Media: Spotify and Apple Music (browsers and other players can't be read by apps outside Apple since macOS 15.4). Volume and brightness: the keys are shown in the notch instead of the system's indicator; outputs without volume control and external displays keep the system's behaviour. Lock screen: shown on your own lock screen, never at the login window. Needs Accessibility for the keys and the menu bar check.")
            }
            Section {
                Toggle("Sound effects", isOn: notch.binding(.sounds))
                Group {
                    Toggle("Lock", isOn: notch.binding(.soundLock))
                    Toggle("Unlock", isOn: notch.binding(.soundUnlock))
                    Toggle("Photo", isOn: notch.binding(.soundPhoto))
                    Toggle("Volume change (follows the system setting)", isOn: notch.binding(.soundVolumeFeedback))
                    SettingSlider(key: .soundVolume, title: "Sound effect volume", unit: "%")
                }
                .disabled(!notch[.sounds])
            } header: {
                Text("Sounds")
            } footer: {
                Explanation(text: "Short sounds from macOS itself (the system's lock, shutter and volume sounds).")
            }
            Section {
                HStack {
                    Spacer()
                    Button("Reset All Notch Settings", role: .destructive) { notch.resetAll() }
                }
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
                Explanation(text: "Luma needs nothing else: no Input Monitoring, no network access. Nothing ever leaves your Mac.")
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
                        Text(Brand.productName).font(.title2.weight(.semibold))
                        Text(Brand.tagline).foregroundStyle(.secondary)
                        Text("Version \(AppInfo.version) (\(AppInfo.build)) · \(Brand.developer)")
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
                Explanation(text: "\(Brand.productName) \(Brand.copyright). MIT licensed.\nDock click handling is derived from WinDock — © 2026 L2M Group Ltd., MIT License.\n⌘⇥ restore and Dock hit-testing ideas from mac-command-reopen — © 2025 Chen, MIT License.\nFull license texts are included in the app bundle (Contents/Resources/LICENSE).")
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
