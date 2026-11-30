import AVFoundation
import Combine
import MediaPlayer
import SwiftUI

/// The queue and AVPlayer. A song's audio comes from the core's local relay (http://127.0.0.1:port/token); the lock
/// screen, Control Center and headphones drive it through MPRemoteCommandCenter and see it in MPNowPlayingInfoCenter.
///
/// When AVPlayer fails, the song is asked for once more with `refresh` (a new link, under the core's rules: during
/// YouTube's cooldown the core refuses at once without a request). After that the error is shown and nothing
/// retries until the listener taps again.
@MainActor
final class PlayerModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, ready, failed(String) }
    enum RepeatMode { case off, all, one }
    enum LyricsState: Equatable { case idle, loading, loaded(Lyrics), missing, failed }

    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var index = 0
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isPlaying = false
    @Published private(set) var elapsed: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var artwork: UIImage?
    @Published private(set) var tint = UIColor(white: 0.3, alpha: 1)
    @Published private(set) var lyrics: LyricsState = .idle
    @Published var showFullPlayer = false
    @Published var showLyrics = false
    @Published private(set) var shuffle = false
    @Published var repeatMode: RepeatMode = .off

    var current: MediaItem? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count || repeatMode == .all }

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var loadTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var itemObservers: Set<AnyCancellable> = []
    private var observers: Set<AnyCancellable> = []
    /// The song already asked for again after a failure (one refresh per selection).
    private var refreshed: String?
    private var sessionActive = false

    init() {
        player.isMuted = ScreenshotMode.muted
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in self?.tick(seconds) }
        }
        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                Task { @MainActor [weak self] in self?.statusChanged(status) }
            }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:))
                Task { @MainActor [weak self] in self?.interrupted(type: type, resume: options?.contains(.shouldResume) ?? false) }
            }
            .store(in: &observers)
        configureRemoteCommands()
    }

    // MARK: Queue

    /// Plays `items` (their songs) starting from `start`.
    func play(_ items: [MediaItem], startAt start: MediaItem) {
        let songs = items.filter(\.isPlayable)
        guard !songs.isEmpty else { return }
        queue = songs
        index = songs.firstIndex(of: start) ?? 0
        shuffle = false
        load()
    }

    func play(_ items: [MediaItem], shuffled: Bool) {
        var songs = items.filter(\.isPlayable)
        guard !songs.isEmpty else { return }
        if shuffled { songs.shuffle() }
        queue = songs
        index = 0
        shuffle = shuffled
        load()
    }

    func togglePlay() {
        switch phase {
        case .failed, .idle:
            if current != nil { load() }
        case .loading:
            break
        case .ready:
            if isPlaying { player.pause() } else { resume() }
        }
    }

    func resume() {
        guard player.currentItem != nil else { return }
        activateSession()
        player.play()
    }

    func pause() { player.pause() }

    func next() {
        guard !queue.isEmpty else { return }
        if index + 1 < queue.count { index += 1 } else if repeatMode == .all { index = 0 } else { return }
        load()
    }

    func previous() {
        guard !queue.isEmpty else { return }
        if elapsed > 3 || index == 0 { seek(to: 0); return }
        index -= 1
        load()
    }

    func seek(to seconds: Double) {
        let target = max(0, duration > 0 ? min(seconds, duration - 0.5) : seconds)
        elapsed = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateNowPlaying() }
        }
    }

    func toggleShuffle() {
        shuffle.toggle()
        guard shuffle, index + 1 < queue.count else { return }
        let upcoming = queue[(index + 1)...].shuffled()
        queue = Array(queue[...index]) + upcoming
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: Loading

    private func load() {
        guard let song = current else { return }
        loadTask?.cancel()
        lyricsTask?.cancel()
        itemObservers.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        phase = .loading
        elapsed = 0
        duration = Double(song.durationSeconds ?? 0)
        lyrics = .idle
        refreshed = nil
        loadArtwork(for: song)
        updateNowPlaying()
        loadTask = Task { [weak self] in await self?.resolve(song, refresh: false) }
        if showLyrics { loadLyrics() }
    }

    private func resolve(_ song: MediaItem, refresh: Bool) async {
        do {
            let found = try await Core.audio(for: song.id, refresh: refresh)
            guard !Task.isCancelled, current == song, let url = URL(string: found.url) else { return }
            activateSession()
            let item = AVPlayerItem(url: url)
            item.preferredForwardBufferDuration = 30
            observe(item, song: song)
            player.replaceCurrentItem(with: item)
            player.play()
            phase = .ready
        } catch {
            guard !Task.isCancelled, current == song else { return }
            if let core = error as? CoreError, core == .Cancelled { return }
            phase = .failed(Core.message(for: error))
            updateNowPlaying()
        }
    }

    private func observe(_ item: AVPlayerItem, song: MediaItem) {
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard status == .failed else { return }
                Task { @MainActor [weak self] in self?.failed(song) }
            }
            .store(in: &itemObservers)
        item.publisher(for: \.duration)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                let seconds = time.seconds
                Task { @MainActor [weak self] in
                    guard let self, self.current == song, seconds.isFinite, seconds > 0 else { return }
                    self.duration = seconds
                    self.updateNowPlaying()
                }
            }
            .store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.finished() } }
            .store(in: &itemObservers)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.failed(song) } }
            .store(in: &itemObservers)
    }

    private func failed(_ song: MediaItem) {
        guard current == song else { return }
        guard refreshed != song.id else {
            phase = .failed(String(localized: "Could not play this song"))
            updateNowPlaying()
            return
        }
        refreshed = song.id
        let position = elapsed
        itemObservers.removeAll()
        player.replaceCurrentItem(with: nil)
        phase = .loading
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.resolve(song, refresh: true)
            if position > 1 { self?.seek(to: position) }
        }
    }

    private func finished() {
        switch repeatMode {
        case .one:
            seek(to: 0)
            player.play()
        case .all where index + 1 >= queue.count:
            index = 0
            load()
        default:
            if index + 1 < queue.count {
                index += 1
                load()
            } else {
                player.pause()
                seek(to: 0)
            }
        }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite, phase == .ready else { return }
        elapsed = seconds
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus) {
        let playing = status != .paused
        guard playing != isPlaying else { return }
        isPlaying = playing
        updateNowPlaying()
    }

    private func interrupted(type: AVAudioSession.InterruptionType?, resume: Bool) {
        switch type {
        case .began: player.pause()
        case .ended: if resume { self.resume() }
        default: break
        }
    }

    private func activateSession() {
        guard !sessionActive else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, policy: .longFormAudio)
            try AVAudioSession.sharedInstance().setActive(true)
            sessionActive = true
        } catch {
            sessionActive = false
        }
    }

    // MARK: Artwork and lyrics

    private func loadArtwork(for song: MediaItem) {
        artworkTask?.cancel()
        artwork = nil
        artworkTask = Task { [weak self] in
            guard let address = Core.art(song.artworkUrl, points: 360, scale: 2),
                  let image = await ImagePipeline.shared.image(address) else { return }
            let color = await Task.detached(priority: .utility) { image.averageColor() }.value
            guard let self, !Task.isCancelled, self.current == song else { return }
            withAnimation(.easeInOut(duration: 0.4)) {
                self.artwork = image
                if let color { self.tint = color }
            }
            self.updateNowPlaying()
        }
    }

    func loadLyrics() {
        guard let song = current, lyrics == .idle else { return }
        lyrics = .loading
        let length = duration > 0 ? duration : Double(song.durationSeconds ?? 0)
        lyricsTask = Task { [weak self] in
            do {
                let found = try await Core.words(title: song.title, artist: song.artists.first ?? song.artistLine, duration: length)
                guard let self, !Task.isCancelled, self.current == song else { return }
                if let found { self.lyrics = .loaded(found) } else { self.lyrics = .missing }
            } catch {
                guard let self, !Task.isCancelled, self.current == song else { return }
                self.lyrics = .failed
            }
        }
    }

    // MARK: Lock screen and Control Center

    private func updateNowPlaying() {
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artistLine,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = Self.nowPlayingArtwork(artwork) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    /// Built outside the main actor: the system asks for the picture on its own queue.
    nonisolated private static func nowPlayingArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlay() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.next() }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let position = event.positionTime
            Task { @MainActor [weak self] in self?.seek(to: position) }
            return .success
        }
    }
}
