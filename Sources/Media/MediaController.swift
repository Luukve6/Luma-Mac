//
//  MediaController.swift
//  Luma
//
//  One place for "what is playing": it watches every supported player and
//  presents the active one (the one playing; otherwise the one that changed
//  last) to the notch. Commands go to that player. Buttons a player can't
//  serve are hidden through `capabilities`.
//

import AppKit

final class MediaController: ObservableObject {
    static let shared = MediaController()

    let players: [ScriptedPlayer] = [SpotifyPlayer(), MusicPlayer()]
    @Published private(set) var active: ScriptedPlayer?

    var onChange: () -> Void = {}
    private var running = false

    private init() {
        for player in players {
            player.onChange = { [weak self] in self?.playerChanged() }
        }
    }

    func start(downloadArtwork: Bool) {
        players.forEach { $0.downloadArtwork = downloadArtwork }
        guard !running else { return }
        running = true
        players.forEach { $0.start() }
    }

    func stop() {
        guard running else { return }
        running = false
        players.forEach { $0.stop() }
        active = nil
    }

    private func playerChanged() {
        let withTrack = players.filter { $0.track != nil }
        let playing = withTrack.filter(\.isPlaying)
        let pick = (playing.isEmpty ? withTrack : playing).max { $0.lastChange < $1.lastChange }
        if pick !== active { active = pick }
        objectWillChange.send()
        onChange()
    }

    // MARK: The active player, as the views read it

    var track: MediaTrack? { active?.track }
    var isPlaying: Bool { active?.isPlaying ?? false }
    var artwork: NSImage? { active?.artwork }
    var accent: NSColor { active?.accent ?? .white }
    var shuffling: Bool { active?.shuffling ?? false }
    var shuffleAvailable: Bool { active?.shuffleAvailable ?? true }
    var repeatMode: RepeatMode { active?.repeatMode ?? .off }
    var capabilities: MediaCapabilities { active?.capabilities ?? [] }
    var appName: String { active?.appName ?? "" }
    var appIcon: NSImage? { active?.appIcon }
    func currentPosition(at date: Date = Date()) -> Double { active?.currentPosition(at: date) ?? 0 }

    func playPause() { active?.playPause() }
    func next() { active?.next() }
    func previous() { active?.previous() }
    func seek(to seconds: Double) { active?.seek(to: seconds) }
    func toggleShuffle() { active?.toggleShuffle() }
    func cycleRepeat() { active?.cycleRepeat() }
}
