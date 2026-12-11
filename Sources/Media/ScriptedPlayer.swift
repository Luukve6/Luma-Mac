//
//  ScriptedPlayer.swift
//  Luma
//
//  Media apps that announce their state themselves: Spotify and Apple Music
//  post a distributed notification on every play/pause/track change, and
//  their AppleScript dictionaries give the rest and take the commands.
//  Public interfaces only; nothing polls — the position is extrapolated
//  from the last report. A script never starts an app: every script first
//  checks that the app is running.
//
//  (The system-wide Now Playing service, MediaRemote, answers only Apple's
//  own processes since macOS 15.4, so browsers and other players can't be
//  read without injecting code into a system binary. Luma doesn't do that.)
//

import AppKit
import CoreImage

struct MediaTrack: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double   // seconds
}

enum RepeatMode: Equatable { case off, all, one }

struct MediaCapabilities: OptionSet {
    let rawValue: Int
    static let shuffle = MediaCapabilities(rawValue: 1)
    static let repeatMode = MediaCapabilities(rawValue: 2)
    static let seek = MediaCapabilities(rawValue: 4)
    static let skip = MediaCapabilities(rawValue: 8)
}

/// One scriptable player. Subclasses give the app's identity, how its
/// notification reads, its scripts and its commands.
class ScriptedPlayer {
    let bundleID: String
    let appName: String
    private let notificationName: String

    private(set) var track: MediaTrack?
    private(set) var isPlaying = false
    private(set) var artwork: NSImage?
    private(set) var accent: NSColor = .white
    var shuffling = false
    /// False while the app itself doesn't allow shuffle for what is
    /// playing (Spotify greys its menu item out, e.g. for autoplay).
    var shuffleAvailable = true
    var repeatMode: RepeatMode = .off
    var capabilities: MediaCapabilities { [.shuffle, .repeatMode, .seek, .skip] }
    /// When this player last changed state (to pick the active one).
    private(set) var lastChange = Date.distantPast
    private var position: Double = 0
    private var positionDate = Date()
    /// When the app last reported its state itself. A script result that
    /// started before that is stale for play state and position.
    private var lastNotification = Date.distantPast

    var onChange: () -> Void = {}
    var downloadArtwork = true

    let scriptQueue: DispatchQueue
    private var observers: [NSObjectProtocol] = []
    var artworkKey: String?

    init(bundleID: String, appName: String, notificationName: String) {
        self.bundleID = bundleID
        self.appName = appName
        self.notificationName = notificationName
        scriptQueue = DispatchQueue(label: "Luma.\(appName)", qos: .userInitiated)
    }

    func start() {
        guard observers.isEmpty else { return }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(notificationName), object: nil, queue: .main) { [weak self] note in
            self?.handle(note.userInfo ?? [:])
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == self?.bundleID { self?.clear() }
        })
        if isRunning { refresh() }
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        clear()
    }

    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    var appIcon: NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }

    /// Playback position now, extrapolated while playing.
    func currentPosition(at date: Date = Date()) -> Double {
        let p = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(0, p), track?.duration ?? p)
    }

    // MARK: Commands (subclasses give the scripts)

    func playPause() { send(playPauseCommand); optimistic { $0.isPlaying.toggle() } }
    func next() { send(nextCommand) }
    func previous() { send(previousCommand) }
    func seek(to seconds: Double) {
        send("set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), seconds))")
        position = seconds
        positionDate = Date()
        changed()
    }
    func toggleShuffle() {}
    func cycleRepeat() {}

    var playPauseCommand: String { "playpause" }
    var nextCommand: String { "next track" }
    var previousCommand: String { "previous track" }

    func optimistic(_ change: (ScriptedPlayer) -> Void) {
        let now = currentPosition()
        change(self)
        position = now
        positionDate = Date()
        changed()
    }

    func send(_ command: String) {
        guard isRunning else { return }
        let name = appName
        scriptQueue.async { [weak self] in
            _ = Self.run("if application \"\(name)\" is running then tell application \"\(name)\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.refresh() }
        }
    }

    // MARK: State

    /// The notification's fields: (state, track) — nil track keeps the old.
    func parse(_ info: [AnyHashable: Any]) -> (state: String, track: MediaTrack?, position: Double?) {
        ("", nil, nil)
    }

    private func handle(_ info: [AnyHashable: Any]) {
        let parsed = parse(info)
        lastNotification = Date()
        if parsed.state == "stopped" { clear(); return }
        let changedTrack = parsed.track?.id != track?.id
        if let t = parsed.track { track = t }
        isPlaying = parsed.state == "playing"
        if let p = parsed.position { position = p; positionDate = Date() }
        changed()
        if changedTrack || artwork == nil { refresh() }
    }

    /// AppleScript returning, separated by U+001E: state, id, title,
    /// artist, album, duration (s), position (s), artwork key, shuffle,
    /// repeat ("off"/"all"/"one").
    var refreshScript: String { "" }

    func refresh() {
        guard isRunning else { return }
        let started = Date()
        let script = "if application \"\(appName)\" is running then\n\(refreshScript)\nend if\nreturn \"\""
        scriptQueue.async { [weak self] in
            guard let result = Self.run(script) else { return }
            let parts = result.components(separatedBy: "\u{1E}")
            guard parts.count >= 10 else { return }
            let number = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
            DispatchQueue.main.async {
                guard let self else { return }
                let fresh = self.lastNotification < started
                if parts[0] == "stopped" { if fresh { self.clear() }; return }
                self.track = MediaTrack(id: parts[1], title: parts[2], artist: parts[3], album: parts[4], duration: number(parts[5]))
                if fresh {
                    self.isPlaying = parts[0] == "playing"
                    self.position = number(parts[6])
                    self.positionDate = Date()
                }
                self.applyReported(shuffle: parts[8] == "true", repeatMode: parts[9])
                self.loadArtwork(key: parts[7])
                self.changed()
            }
        }
    }

    func applyReported(shuffle: Bool, repeatMode: String) {
        shuffling = shuffle
        self.repeatMode = repeatMode == "one" ? .one : repeatMode == "all" ? .all : .off
    }

    func changed() {
        lastChange = Date()
        onChange()
    }

    private func clear() {
        guard track != nil || isPlaying else { return }
        track = nil
        isPlaying = false
        artwork = nil
        artworkKey = nil
        changed()
    }

    /// Loads the cover for a key (a URL, or a track id) if it is new.
    private func loadArtwork(key: String) {
        guard downloadArtwork else { artwork = nil; return }
        guard !key.isEmpty, key != artworkKey else { return }
        artworkKey = key
        fetchArtwork(key: key) { [weak self] image in
            let accent = image.map(Self.accentColor) ?? .white
            DispatchQueue.main.async {
                guard let self, self.artworkKey == key else { return }
                self.artwork = image
                self.accent = accent
                self.changed()
            }
        }
    }

    func fetchArtwork(key: String, done: @escaping (NSImage?) -> Void) { done(nil) }

    /// The cover's average color, lifted so it reads on black (used for
    /// the waveform, like the system's own players).
    static func accentColor(of image: NSImage) -> NSColor {
        guard let tiff = image.tiffRepresentation, let ci = CIImage(data: tiff),
              let filter = CIFilter(name: "CIAreaAverage", parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
              let output = filter.outputImage else { return .white }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull()]).render(output, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        let color = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(1, s * 1.2), brightness: max(0.75, b), alpha: 1)
    }

    static func run(_ source: String) -> String? { runDescriptor(source)?.stringValue }

    static func runDescriptor(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { Log.core.debug("media script error: \(String(describing: error[NSAppleScript.errorNumber]), privacy: .public)") }
        return result
    }

    /// Presses a menu item of the app (by any of its localized titles)
    /// through Accessibility — for commands the app's script dictionary
    /// accepts but ignores.
    func pressMenuItem(_ titles: Set<String>) -> Bool {
        guard let item = menuItem(titles), menuItemFlag(item, kAXEnabledAttribute) else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    /// Whether the menu item exists and is enabled, and whether it has a
    /// check mark; nil without Accessibility or without the item.
    func menuItemState(_ titles: Set<String>) -> (enabled: Bool, checked: Bool)? {
        guard let item = menuItem(titles) else { return nil }
        var mark: CFTypeRef?
        AXUIElementCopyAttributeValue(item, kAXMenuItemMarkCharAttribute as CFString, &mark)
        let checked = (mark as? String).map { !$0.isEmpty } ?? false
        return (menuItemFlag(item, kAXEnabledAttribute), checked)
    }

    private func menuItemFlag(_ item: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        AXUIElementCopyAttributeValue(item, attribute as CFString, &value)
        return (value as? Bool) ?? true
    }

    private func menuItem(_ titles: Set<String>) -> AXUIElement? {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
        func children(_ element: AXUIElement) -> [AXUIElement] {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
            return value as? [AXUIElement] ?? []
        }
        func title(_ element: AXUIElement) -> String {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value)
            return value as? String ?? ""
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(root, kAXMenuBarAttribute as CFString, &bar) == .success, let bar else { return nil }
        for top in children(bar as! AXUIElement) {
            for menu in children(top) {
                for item in children(menu) where titles.contains(title(item).lowercased()) {
                    return item
                }
            }
        }
        return nil
    }
}

// MARK: - Spotify

final class SpotifyPlayer: ScriptedPlayer {
    private lazy var session = URLSession(configuration: .ephemeral)
    private var shuffleKnownLocally = false
    private var repeatKnownLocally = false
    /// Spotify checks its Shuffle menu item once shuffle is on; from the
    /// first check mark seen, that mark is the truth.
    private var menuShowsShuffle = false
    private static let shuffleTitles: Set<String> = ["shuffle", "willekeurig", "willekeurig afspelen", "shuffle afspelen"]

    /// After every refresh: whether Spotify allows shuffle right now, and
    /// its state from the menu's check mark.
    override func refresh() {
        super.refresh()
        guard isRunning else { return }
        scriptQueue.async { [weak self] in
            guard let self, let state = self.menuItemState(Self.shuffleTitles) else { return }
            DispatchQueue.main.async {
                if state.checked { self.menuShowsShuffle = true }
                let shuffling = self.menuShowsShuffle && state.enabled ? state.checked : self.shuffling
                guard state.enabled != self.shuffleAvailable || shuffling != self.shuffling else { return }
                self.shuffleAvailable = state.enabled
                self.shuffling = shuffling
                self.changed()
            }
        }
    }

    init() {
        super.init(bundleID: "com.spotify.client", appName: "Spotify", notificationName: "com.spotify.client.PlaybackStateChanged")
    }

    override func parse(_ info: [AnyHashable: Any]) -> (state: String, track: MediaTrack?, position: Double?) {
        let state = (info["Player State"] as? String ?? "").lowercased()
        let id = info["Track ID"] as? String ?? track?.id ?? ""
        let duration = ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000
        let t = MediaTrack(id: id, title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "",
                           album: info["Album"] as? String ?? "", duration: duration)
        return (state, t, (info["Playback Position"] as? NSNumber)?.doubleValue)
    }

    override var refreshScript: String {
        let sep = "\u{1E}"
        return """
        tell application "Spotify"
            set t to current track
            return (player state as string) & "\(sep)" & (id of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & (((duration of t) / 1000) as string) & "\(sep)" & ((player position) as string) & "\(sep)" & (artwork url of t) & "\(sep)" & (shuffling as string) & "\(sep)" & "off"
        end tell
        """
    }

    /// Spotify reports shuffle and repeat as off and ignores `set` from
    /// AppleScript, so both go through its own Playback menu items, and the
    /// island keeps the state once it has changed it.
    override func applyReported(shuffle: Bool, repeatMode: String) {
        if !shuffleKnownLocally { shuffling = shuffle }
    }

    override func toggleShuffle() {
        optimistic { $0.shuffling.toggle() }
        shuffleKnownLocally = true
        guard isRunning else { return }
        scriptQueue.async { [weak self] in
            guard let self else { return }
            if let state = self.menuItemState(Self.shuffleTitles) {
                // Greyed out by Spotify: nothing changes, say so.
                guard state.enabled, self.pressMenuItem(Self.shuffleTitles) else {
                    DispatchQueue.main.async {
                        self.shuffling.toggle()
                        self.shuffleAvailable = false
                        self.changed()
                    }
                    return
                }
            } else {
                _ = Self.run("if application \"Spotify\" is running then tell application \"Spotify\" to set shuffling to not shuffling")
            }
        }
    }

    override func cycleRepeat() {
        optimistic { $0.repeatMode = $0.repeatMode == .off ? .all : $0.repeatMode == .all ? .one : .off }
        repeatKnownLocally = true
        guard isRunning else { return }
        scriptQueue.async { [weak self] in
            _ = self?.pressMenuItem(["repeat", "herhalen", "herhaal"])
        }
    }

    override func fetchArtwork(key: String, done: @escaping (NSImage?) -> Void) {
        guard let url = URL(string: key), url.scheme == "https" else { done(nil); return }
        session.dataTask(with: url) { data, _, _ in done(data.flatMap(NSImage.init(data:))) }.resume()
    }
}

// MARK: - Apple Music

final class MusicPlayer: ScriptedPlayer {
    init() {
        super.init(bundleID: "com.apple.Music", appName: "Music", notificationName: "com.apple.Music.playerInfo")
    }

    override func parse(_ info: [AnyHashable: Any]) -> (state: String, track: MediaTrack?, position: Double?) {
        let state = (info["Player State"] as? String ?? "").lowercased()
        guard let name = info["Name"] as? String else { return (state, nil, nil) }
        let id = (info["PersistentID"] as? NSNumber)?.stringValue ?? name
        let duration = ((info["Total Time"] as? NSNumber)?.doubleValue ?? 0) / 1000
        let t = MediaTrack(id: id, title: name, artist: info["Artist"] as? String ?? "",
                           album: info["Album"] as? String ?? "", duration: duration)
        return (state, t, nil)
    }

    override var refreshScript: String {
        let sep = "\u{1E}"
        return """
        tell application "Music"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & "\(sep)" & (persistent ID of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & ((duration of t) as string) & "\(sep)" & ((player position) as string) & "\(sep)" & (persistent ID of t) & "\(sep)" & (shuffle enabled as string) & "\(sep)" & (song repeat as string)
        end tell
        """
    }

    override func toggleShuffle() {
        optimistic { $0.shuffling.toggle() }
        send("set shuffle enabled to \(shuffling ? "true" : "false")")
    }

    override func cycleRepeat() {
        optimistic { $0.repeatMode = $0.repeatMode == .off ? .all : $0.repeatMode == .all ? .one : .off }
        send("set song repeat to \(repeatMode == .off ? "off" : repeatMode == .all ? "all" : "one")")
    }

    override func fetchArtwork(key: String, done: @escaping (NSImage?) -> Void) {
        scriptQueue.async {
            let d = Self.runDescriptor("""
            if application "Music" is running then
                tell application "Music"
                    if (count of artworks of current track) > 0 then return raw data of artwork 1 of current track
                end tell
            end if
            return ""
            """)
            done(d.flatMap { $0.data.isEmpty ? nil : NSImage(data: $0.data) })
        }
    }
}
