//
//  SpotifyBridge.swift
//  MacShift
//
//  What Spotify is playing, through public interfaces only: Spotify posts a
//  distributed notification on every play/pause/track change, and its
//  AppleScript dictionary gives the rest (artwork URL, position, shuffle)
//  and takes the commands. Nothing polls: the state is pushed by Spotify,
//  and the position is extrapolated from the last report.
//
//  The cover is downloaded from the URL Spotify gives (Spotify's own image
//  server) — one small image per song, only when "Album art" is on.
//

import AppKit
import CoreImage

final class SpotifyBridge: ObservableObject {
    static let bundleID = "com.spotify.client"

    struct Track: Equatable {
        var id: String
        var name: String
        var artist: String
        var album: String
        var duration: Double   // seconds
    }

    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: NSColor = .white
    @Published private(set) var shuffling = false
    private var position: Double = 0
    private var positionDate = Date()
    /// When Spotify last reported its state itself. A script result that
    /// started before that is stale for play state and position.
    private var lastNotification = Date.distantPast

    var onChange: () -> Void = {}
    var downloadArtwork = true

    private let scriptQueue = DispatchQueue(label: "MacShift.Spotify", qos: .userInitiated)
    private var artworkURL: String?
    private var observers: [NSObjectProtocol] = []
    private lazy var session = URLSession(configuration: .ephemeral)

    func start() {
        guard observers.isEmpty else { return }
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] note in
            self?.handle(note.userInfo ?? [:])
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier == Self.bundleID { self?.clear() }
        })
        if Self.isRunning { refresh() }
    }

    func stop() {
        observers.forEach { DistributedNotificationCenter.default().removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        clear()
    }

    static var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }

    /// Playback position now, extrapolated while playing.
    func currentPosition(at date: Date = Date()) -> Double {
        let p = isPlaying ? position + date.timeIntervalSince(positionDate) : position
        return min(max(0, p), track?.duration ?? p)
    }

    // MARK: Commands

    func playPause() { send("playpause"); optimistic { $0.isPlaying.toggle() } }
    func next() { send("next track") }
    func previous() { send("previous track") }
    /// Spotify accepts `set shuffling` from AppleScript but ignores it (and
    /// keeps reporting false), so shuffle goes through Spotify's own
    /// Playback ▸ Shuffle menu item, with Accessibility (which MacShift
    /// asks for anyway). From then on the island keeps the state itself.
    func toggleShuffle() {
        optimistic { $0.shuffling.toggle() }
        shuffleKnownLocally = true
        guard Self.isRunning else { return }
        scriptQueue.async {
            if !Self.pressShuffleMenuItem() {
                _ = Self.run("tell application \"Spotify\" to set shuffling to not shuffling")
            }
        }
    }
    private var shuffleKnownLocally = false

    private static func pressShuffleMenuItem() -> Bool {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").first else { return false }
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
        guard AXUIElementCopyAttributeValue(root, kAXMenuBarAttribute as CFString, &bar) == .success, let bar else { return false }
        let titles: Set<String> = ["shuffle", "willekeurig", "willekeurig afspelen", "shuffle afspelen"]
        for top in children(bar as! AXUIElement) {
            for menu in children(top) {
                for item in children(menu) where titles.contains(title(item).lowercased()) {
                    return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
                }
            }
        }
        return false
    }
    func seek(to seconds: Double) {
        send("set player position to \(String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), seconds))")
        position = seconds
        positionDate = Date()
        onChange()
    }

    private func optimistic(_ change: (SpotifyBridge) -> Void) {
        let now = currentPosition()
        change(self)
        position = now
        positionDate = Date()
        onChange()
    }

    private func send(_ command: String) {
        guard Self.isRunning else { return }
        scriptQueue.async { [weak self] in
            _ = Self.run("tell application \"Spotify\" to \(command)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self?.refresh() }
        }
    }

    // MARK: State

    private func handle(_ info: [AnyHashable: Any]) {
        let state = info["Player State"] as? String ?? ""
        lastNotification = Date()
        if state == "Stopped" { clear(); return }
        let id = info["Track ID"] as? String ?? track?.id ?? ""
        let duration = ((info["Duration"] as? NSNumber)?.doubleValue ?? 0) / 1000
        let newTrack = Track(id: id, name: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "",
                             album: info["Album"] as? String ?? "", duration: duration)
        let changed = newTrack.id != track?.id
        track = newTrack
        isPlaying = state == "Playing"
        if let p = (info["Playback Position"] as? NSNumber)?.doubleValue { position = p; positionDate = Date() }
        onChange()
        // Artwork and shuffle aren't in the notification.
        if changed || artwork == nil { refresh() }
    }

    /// Full state through AppleScript (asks once for Automation permission).
    func refresh() {
        guard Self.isRunning else { return }
        let started = Date()
        scriptQueue.async { [weak self] in
            let sep = "\u{1E}"
            let script = """
            if application "Spotify" is running then
                tell application "Spotify"
                    set t to current track
                    return (player state as string) & "\(sep)" & (id of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & ((duration of t) as string) & "\(sep)" & ((player position) as string) & "\(sep)" & (artwork url of t) & "\(sep)" & (shuffling as string)
                end tell
            end if
            return ""
            """
            guard let result = Self.run(script) else { return }
            let parts = result.components(separatedBy: sep)
            guard parts.count >= 9 else { return }
            let number = { (s: String) in Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0 }
            DispatchQueue.main.async {
                guard let self else { return }
                let fresh = self.lastNotification < started
                if parts[0] == "stopped" { if fresh { self.clear() }; return }
                self.track = Track(id: parts[1], name: parts[2], artist: parts[3], album: parts[4], duration: number(parts[5]) / 1000)
                if fresh {
                    self.isPlaying = parts[0] == "playing"
                    self.position = number(parts[6])
                    self.positionDate = Date()
                }
                if !self.shuffleKnownLocally { self.shuffling = parts[8] == "true" }
                self.loadArtwork(parts[7])
                self.onChange()
            }
        }
    }

    private func clear() {
        guard track != nil || isPlaying else { return }
        track = nil
        isPlaying = false
        artwork = nil
        artworkURL = nil
        onChange()
    }

    private func loadArtwork(_ urlString: String) {
        guard downloadArtwork else { artwork = nil; return }
        guard urlString != artworkURL, let url = URL(string: urlString), url.scheme == "https" else { return }
        artworkURL = urlString
        session.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let image = NSImage(data: data) else { return }
            let accent = Self.accentColor(of: image)
            DispatchQueue.main.async {
                guard let self, self.artworkURL == urlString else { return }
                self.artwork = image
                self.accent = accent
                self.onChange()
            }
        }.resume()
    }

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

    private static func run(_ source: String) -> String? {
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { Log.core.debug("spotify script error: \(String(describing: error[NSAppleScript.errorNumber]), privacy: .public)") }
        return result?.stringValue
    }
}
