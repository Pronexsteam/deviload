import AVFoundation
import Combine
import MediaPlayer
import SwiftUI

/// The queue and AVPlayer. A song plays from its saved file when it is downloaded, otherwise from the core's local
/// relay (http://127.0.0.1:port/token). The lock screen, Control Center and headphones drive it through
/// MPRemoteCommandCenter and see it in MPNowPlayingInfoCenter.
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
    @Published private(set) var artwork: UIImage?
    @Published private(set) var tint = UIColor(white: 0.3, alpha: 1)
    /// Three colours of the cover, for the ambient background.
    @Published private(set) var palette: [UIColor] = [UIColor(white: 0.3, alpha: 1), UIColor(white: 0.2, alpha: 1), UIColor(white: 0.12, alpha: 1)]
    /// The position and length, published apart so that only the views showing time redraw on every tick.
    let clock = PlaybackClock()
    /// The song's music video, when the listener turns it on.
    let clip = ClipPlayer()
    /// A short line under the title while the player moves on from a song that could not play.
    @Published private(set) var notice: String?
    var elapsed: Double { clock.elapsed }
    var duration: Double { clock.duration }
    @Published private(set) var lyrics: LyricsState = .idle
    /// Songs played in this session, newest first.
    @Published private(set) var history: [MediaItem] = []
    /// Whether the current song plays from its saved file.
    @Published private(set) var playingOffline = false
    @Published var showFullPlayer = false
    @Published var showLyrics = false
    @Published var showQueue = false
    @Published private(set) var shuffle = false
    @Published var repeatMode: RepeatMode = .off

    var current: MediaItem? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count || repeatMode == .all }
    /// The songs after the current one.
    var upNext: [MediaItem] { queue.count > index + 1 ? Array(queue[(index + 1)...]) : [] }

    private weak var library: LibraryStore?
    private weak var downloads: DownloadCenter?
    private let player = AVPlayer()
    private var timeObserver: Any?
    private var loadTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var itemObservers: Set<AnyCancellable> = []
    private var observers: Set<AnyCancellable> = []
    /// Names the current selection; work for an older selection is dropped when it finishes.
    private var token = UUID()
    /// The selection already asked for again after a failure (one refresh per selection).
    private var refreshed: UUID?
    /// The real length of the current song (the core's, from the format or the saved file's index; else the
    /// catalog's). AVPlayer reads about twice the length of these files, so its own value is used only without one.
    private var knownLength: Double?
    /// The song now playing and the furthest it got, told to the library when it ends or the listener moves on.
    private var listening: (song: MediaItem, furthest: Double)?
    private var ended = false
    /// How the current selection has been retried after AVPlayer failed: a fresh link, then the whole file.
    private var attempts = 0
    private var lastStream: URL?
    /// Songs that failed in a row; after three the player stops moving on by itself.
    private var failuresInRow = 0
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

    /// The library (Recently played) and the saved songs (offline playback).
    func attach(library: LibraryStore, downloads: DownloadCenter) {
        self.library = library
        self.downloads = downloads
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

    /// Puts a song right after the current one.
    func playNext(_ item: MediaItem) {
        guard item.isPlayable else { return }
        if current == nil { play([item], startAt: item); return }
        queue.insert(item, at: index + 1)
    }

    /// Puts a song at the end of the queue.
    func addToQueue(_ item: MediaItem) {
        guard item.isPlayable else { return }
        if current == nil { play([item], startAt: item); return }
        queue.append(item)
    }

    func moveUpNext(from source: IndexSet, to destination: Int) {
        var rest = upNext
        rest.move(fromOffsets: source, toOffset: destination)
        queue = Array(queue.prefix(index + 1)) + rest
    }

    func removeUpNext(at offsets: IndexSet) {
        var rest = upNext
        rest.remove(atOffsets: offsets)
        queue = Array(queue.prefix(index + 1)) + rest
    }

    /// Plays a song of Up Next now; the songs before it are skipped.
    func jump(toUpNext position: Int) {
        let target = index + 1 + position
        guard queue.indices.contains(target) else { return }
        index = target
        load()
    }

    /// Plays a song from the history now, keeping the rest of the queue after it.
    func replay(_ item: MediaItem) {
        guard item.isPlayable else { return }
        if current == nil { play([item], startAt: item); return }
        queue.insert(item, at: index + 1)
        index += 1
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
        clock.elapsed = target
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
        reportListening(completed: false)
        let selection = UUID()
        token = selection
        loadTask?.cancel()
        lyricsTask?.cancel()
        itemObservers.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        phase = .loading
        playingOffline = false
        ended = false
        clock.elapsed = 0
        knownLength = song.durationSeconds.map(Double.init)
        clock.duration = knownLength ?? 0
        lyrics = .idle
        refreshed = nil
        attempts = 0
        notice = nil
        loadTask = Task { [weak self] in await self?.begin(song, selection: selection) }
    }

    private func begin(_ original: MediaItem, selection: UUID) async {
        var song = original
        if song.needsMatch {
            loadArtwork(for: song, selection: selection)
            updateNowPlaying()
            do {
                guard let found = try await Core.match(song) else {
                    if token == selection { fail(String(localized: "This song was not found on YouTube Music")) }
                    return
                }
                guard token == selection, queue.indices.contains(index) else { return }
                song = found
                queue[index] = found
                if let seconds = found.durationSeconds { knownLength = Double(seconds); clock.duration = Double(seconds) }
            } catch {
                if token == selection { fail(Core.message(for: error)) }
                return
            }
        }
        loadArtwork(for: song, selection: selection)
        updateNowPlaying()
        if showLyrics { loadLyrics() }
        clip.songChanged(to: song)
        await resolve(song, selection: selection, refresh: false)
    }

    private func resolve(_ song: MediaItem, selection: UUID, refresh: Bool) async {
        if !refresh, let file = downloads?.fileURL(for: song.id) {
            useLength(downloads?.lengthSeconds(for: song.id))
            start(Self.item(for: file), song: song, selection: selection, offline: true)
            return
        }
        do {
            let found = try await Core.audio(for: song.id, refresh: refresh)
            guard token == selection, let url = URL(string: found.url) else { return }
            useLength(found.durationMs.map { Double($0) / 1000 })
            lastStream = url
            start(Self.item(for: url), song: song, selection: selection, offline: false)
        } catch {
            guard token == selection else { return }
            if let core = error as? CoreError, core == .Cancelled { return }
            var limited = false
            if case .Limited? = error as? CoreError { limited = true }
            fail(Core.message(for: error), song: song, limited: limited)
        }
    }

    private static func item(for url: URL) -> AVPlayerItem { AVPlayerItem(url: url) }

    private func useLength(_ seconds: Double?) {
        guard let seconds, seconds.isFinite, seconds > 1 else { return }
        knownLength = seconds
        clock.duration = seconds
        updateNowPlaying()
    }

    /// Tells the library how far the song got (Listen again, favourite artists).
    private func reportListening(completed: Bool) {
        guard let (song, furthest) = listening else { return }
        listening = nil
        library?.recordListening(song, seconds: furthest, duration: duration, skipped: !completed)
    }

    private func start(_ item: AVPlayerItem, song: MediaItem, selection: UUID, offline: Bool) {
        activateSession()
        item.preferredForwardBufferDuration = 30
        observe(item, song: song, selection: selection)
        player.replaceCurrentItem(with: item)
        player.play()
        phase = .ready
        playingOffline = offline
        listening = (song, 0.0)
        failuresInRow = 0
        history.removeAll { $0.id == song.id }
        history.insert(song, at: 0)
        if history.count > 50 { history.removeLast(history.count - 50) }
        library?.recordPlay(song)
    }

    private func fail(_ message: String, song: MediaItem? = nil, limited: Bool = false) {
        phase = .failed(message)
        updateNowPlaying()
        let title = song?.title ?? current?.title ?? ""
        Diagnostics.note("Could not play \u{201C}\(title)\u{201D}: \(message)")
        // Move on after a short notice, unless YouTube asked to wait (then every song would fail the same way)
        // or several songs in a row failed.
        failuresInRow += 1
        guard !limited, failuresInRow < 3, hasNext else { return }
        let selection = token
        notice = String(localized: "Skipping to the next song\u{2026}")
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.token == selection, case .failed = self.phase else { return }
            self.next()
        }
    }

    private func observe(_ item: AVPlayerItem, song: MediaItem, selection: UUID) {
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard status == .failed else { return }
                Task { @MainActor [weak self] in self?.failed(song, selection: selection) }
            }
            .store(in: &itemObservers)
        item.publisher(for: \.duration)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] time in
                let seconds = time.seconds
                Task { @MainActor [weak self] in
                    // AVPlayer's own reading only when the real length is unknown.
                    guard let self, self.token == selection, self.knownLength == nil, seconds.isFinite, seconds > 0 else { return }
                    self.clock.duration = seconds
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
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.failed(song, selection: selection) } }
            .store(in: &itemObservers)
    }

    private func failed(_ song: MediaItem, selection: UUID) {
        guard token == selection else { return }
        let reason = player.currentItem?.error?.localizedDescription ?? "unknown"
        Diagnostics.note("AVPlayer stopped \u{201C}\(song.title)\u{201D} (attempt \(attempts + 1)): \(reason)")
        // Third try: the whole song through the relay into a file, which AVPlayer then plays from disk.
        if refreshed == selection, attempts == 1, let stream = lastStream {
            attempts = 2
            itemObservers.removeAll()
            player.replaceCurrentItem(with: nil)
            phase = .loading
            loadTask?.cancel()
            loadTask = Task { [weak self] in await self?.playWhole(stream, song: song, selection: selection) }
            return
        }
        guard refreshed != selection else {
            fail(String(localized: "Could not play this song"), song: song)
            return
        }
        refreshed = selection
        attempts = 1
        let position = elapsed
        itemObservers.removeAll()
        player.replaceCurrentItem(with: nil)
        phase = .loading
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            await self?.resolve(song, selection: selection, refresh: true)
            if position > 1 { self?.seek(to: position) }
        }
    }

    /// The song fetched whole from the relay into Caches, then played from the file.
    private func playWhole(_ stream: URL, song: MediaItem, selection: UUID) async {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("Playback", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("song-\(UUID().uuidString).m4a")
        do {
            let (temporary, response) = try await URLSession.shared.download(from: stream)
            guard token == selection, (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else { return }
            try FileManager.default.moveItem(at: temporary, to: file)
            start(Self.item(for: file), song: song, selection: selection, offline: false)
        } catch {
            guard token == selection else { return }
            fail(String(localized: "Could not play this song"), song: song)
        }
    }

    private func finished() {
        reportListening(completed: true)
        switch repeatMode {
        case .one:
            ended = false
            listening = current.map { ($0, 0.0) }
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
                ended = false
                seek(to: 0)
            }
        }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite, phase == .ready else { return }
        let length = knownLength ?? 0
        clock.elapsed = length > 0 ? min(seconds, length) : seconds
        if let current = listening, seconds > current.furthest { listening = (current.song, seconds) }
        // The file's audio ends at the real length; AVPlayer would go on playing silence to the length it misread.
        if length > 0, seconds >= length - 0.3, !ended {
            ended = true
            finished()
        }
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

    private func loadArtwork(for song: MediaItem, selection: UUID) {
        artworkTask?.cancel()
        artwork = nil
        let local = downloads?.coverURL(for: song.id)
        artworkTask = Task { [weak self] in
            var image: UIImage?
            if let local, let data = try? Data(contentsOf: local) { image = UIImage(data: data) }
            if image == nil {
                // A large cover for the full player and the lock screen.
                image = await ImagePipeline.shared.image(Core.artCandidates(song.artworkUrl, pixels: 1200))
            }
            guard let image else { return }
            let colors = await Task.detached(priority: .utility) { (image.averageColor(), image.palette()) }.value
            guard let self, !Task.isCancelled, self.token == selection else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                self.artwork = image
                if let color = colors.0 { self.tint = color }
                if colors.1.count == 3 { self.palette = colors.1 }
            }
            self.updateNowPlaying()
        }
    }

    func loadLyrics() {
        guard let song = current, lyrics == .idle else { return }
        lyrics = .loading
        let selection = token
        let length = duration > 0 ? duration : Double(song.durationSeconds ?? 0)
        lyricsTask = Task { [weak self] in
            do {
                let found = try await Core.words(title: song.title, artist: song.artists.first ?? song.artistLine, duration: length)
                guard let self, !Task.isCancelled, self.token == selection else { return }
                if let found { self.lyrics = .loaded(found) } else { self.lyrics = .missing }
            } catch {
                guard let self, !Task.isCancelled, self.token == selection else { return }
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
