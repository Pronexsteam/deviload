import AVFoundation
import Combine
import MediaPlayer
import SwiftUI
import UIKit

/// The queue and AVPlayer. A song plays from its saved file when it is downloaded, otherwise from the core's local
/// relay (http://127.0.0.1:port/token). The lock screen, Control Center and headphones drive it through
/// MPRemoteCommandCenter and see it in MPNowPlayingInfoCenter.
///
/// When AVPlayer fails, the song is asked for once more with `refresh` (a new link, under the core's rules: during
/// YouTube's cooldown the core refuses at once without a request). After that the error is shown and nothing
/// retries until the listener taps again.
///
/// Two players ("decks") take turns for crossfades and DJ mixes: the next song is prepared ahead (the core
/// preloads it at its background pace), starts on the idle deck, the two volumes cross, and the decks swap. Each
/// item carries the equalizer's audio tap. The speed, the sleep timer and smart shuffle are here too.
///
/// The next song is prepared ahead without a transition too, and a background task is held from the end of one song
/// until the next one sounds: nothing plays in between, and iOS suspends a silent app behind a locked screen.
@MainActor
final class PlayerModel: ObservableObject {
    enum Phase: Equatable { case idle, loading, ready, failed(String) }
    enum RepeatMode { case off, all, one }
    enum LyricsState: Equatable { case idle, loading, loaded(Lyrics), missing, failed }
    enum ShuffleMode { case off, on, smart }
    enum SleepTimer: Equatable { case off, at(Date), endOfSong }

    @Published private(set) var queue: [MediaItem] = []
    @Published private(set) var index = 0
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var isPlaying = false
    /// What the listener asked for last: play (true) or pause. A song still loading starts only when this is true.
    @Published private(set) var wantsPlay = false
    @Published private(set) var artwork: UIImage?
    @Published private(set) var tint = UIColor(white: 0.3, alpha: 1)
    /// Three colours of the cover, for the ambient background.
    @Published private(set) var palette: [UIColor] = [UIColor(white: 0.3, alpha: 1), UIColor(white: 0.2, alpha: 1), UIColor(white: 0.12, alpha: 1)]
    /// The position and length, published apart so that only the views showing time redraw on every tick.
    let clock = PlaybackClock()
    /// The song's music video, when the listener turns it on.
    let clip = ClipPlayer()
    /// The song's Canvas, for a look that shows it.
    let canvas = CanvasPlayer()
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
    @Published var showSound = false
    @Published private(set) var shuffleMode: ShuffleMode = .off
    @Published var repeatMode: RepeatMode = .off
    /// The playback speed (1 = normal); the music video follows it.
    @Published private(set) var speed: Double = 1
    @Published private(set) var sleep: SleepTimer = .off
    /// Whether two songs are crossing now (a crossfade or a DJ mix).
    @Published private(set) var crossfading = false

    /// Loading a song that will play as soon as it is there (not one paused meanwhile).
    var isStarting: Bool { phase == .loading && wantsPlay }
    var shuffle: Bool { shuffleMode != .off }
    var current: MediaItem? { queue.indices.contains(index) ? queue[index] : nil }
    var hasNext: Bool { index + 1 < queue.count || repeatMode == .all }
    /// The songs after the current one.
    var upNext: [MediaItem] { queue.count > index + 1 ? Array(queue[(index + 1)...]) : [] }
    /// Whether a queued song is one of smart shuffle's recommendations.
    func isRecommendation(_ item: MediaItem) -> Bool { shuffleMode == .smart && smart.isRecommendation(id: item.id) }

    private weak var library: LibraryStore?
    private weak var downloads: DownloadCenter?
    private let settings = SoundSettings.shared
    private var player = AVPlayer()
    /// The idle deck: the next song starts here for a crossfade.
    private var spare = AVPlayer()
    private weak var boundDeck: AVPlayer?
    private var timeObserver: Any?
    private var loadTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?
    private var artworkTask: Task<Void, Never>?
    private var itemObservers: Set<AnyCancellable> = []
    private var deckObservers: Set<AnyCancellable> = []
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
    /// A call or another app stopped a song that was playing: it goes on when iOS says so.
    private var resumeAfterInterruption = false
    /// When the player last went quiet: iOS may pause it just before it reports the interruption.
    private var quietSince = Date.distantPast
    /// Keeps the app awake in the background while no song sounds (a change of songs, the pause after a failure).
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    // Transitions
    private struct Prepared { let song: MediaItem; let url: URL; let offline: Bool; let length: Double? }
    private var prepared: Prepared?
    private var preparedFor: UUID?
    private var matchedFor: UUID?
    private var analysedFor: UUID?
    private var djPlan: MixPlan?
    private var transitionTask: Task<Void, Never>?
    private var sleepTask: Task<Void, Never>?
    private var sleepFactor: Float = 1
    private var speedTask: Task<Void, Never>?
    /// The beats a planned DJ mix was made from: the end of this song and the start of the next.
    private var djGrids: (out: BeatGrid, in: BeatGrid)?
    // Smart shuffle
    private let smart = SmartShuffle()
    private var recommendationsFetched = false

    init() {
        speed = settings.speed
        configureDecks()
        bind(player)
        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
                let options = (note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt).map(AVAudioSession.InterruptionOptions.init(rawValue:))
                Task { @MainActor [weak self] in self?.interrupted(type: type, resume: options?.contains(.shouldResume) ?? false) }
            }
            .store(in: &observers)
        NotificationCenter.default.publisher(for: AVAudioSession.mediaServicesWereResetNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.mediaServicesReset() } }
            .store(in: &observers)
        configureRemoteCommands()
        clip.attach(self)
    }

    private func configureDecks() {
        for deck in [player, spare] {
            deck.isMuted = ScreenshotMode.muted
            deck.defaultRate = Float(speed)
        }
    }

    /// The library (Recently played) and the saved songs (offline playback).
    func attach(library: LibraryStore, downloads: DownloadCenter) {
        self.library = library
        self.downloads = downloads
    }

    /// The clock and the play state follow this deck.
    private func bind(_ deck: AVPlayer) {
        if let timeObserver, let boundDeck { boundDeck.removeTimeObserver(timeObserver) }
        deckObservers.removeAll()
        timeObserver = deck.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            let seconds = time.seconds
            Task { @MainActor [weak self] in self?.tick(seconds) }
        }
        deck.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                Task { @MainActor [weak self] in self?.statusChanged(status) }
            }
            .store(in: &deckObservers)
        boundDeck = deck
    }

    // MARK: Queue

    /// Plays `items` (their songs) starting from `start`.
    func play(_ items: [MediaItem], startAt start: MediaItem) {
        let songs = items.filter(\.isPlayable)
        guard !songs.isEmpty else { return }
        resetSmart()
        queue = songs
        index = songs.firstIndex(of: start) ?? 0
        shuffleMode = .off
        load()
    }

    func play(_ items: [MediaItem], shuffled: Bool) {
        var songs = items.filter(\.isPlayable)
        guard !songs.isEmpty else { return }
        resetSmart()
        if shuffled { songs = smartShuffleOrder(items: songs, dj: false, currentBpm: nil) }
        queue = songs
        index = 0
        shuffleMode = shuffled ? .on : .off
        load()
    }

    /// Puts a song right after the current one.
    func playNext(_ item: MediaItem) {
        guard item.isPlayable else { return }
        if current == nil { play([item], startAt: item); return }
        queue.insert(item, at: index + 1)
        forgetPrepared()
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
        forgetPrepared()
    }

    func removeUpNext(at offsets: IndexSet) {
        var rest = upNext
        for offset in offsets where rest.indices.contains(offset) { smart.forget(id: rest[offset].id) }
        rest.remove(atOffsets: offsets)
        queue = Array(queue.prefix(index + 1)) + rest
        forgetPrepared()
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
            if wantsPlay { pause() } else { resume() }
        case .ready:
            if isPlaying { pause() } else { resume() }
        }
    }

    /// Play, from the app, the lock screen or headphones. A song that failed is loaded again; one still loading
    /// starts when it is there.
    func resume() {
        guard current != nil else { return }
        resumeAfterInterruption = false
        switch phase {
        case .failed, .idle:
            load()
        case .loading:
            wantsPlay = true
            holdBackground()
            updateNowPlaying()
        case .ready:
            guard player.currentItem != nil else { return }
            wantsPlay = true
            activateSession()
            player.defaultRate = Float(speed)
            player.play()
            if crossfading { spare.play() }
        }
    }

    /// Pause. A song still loading then waits for Play, and the player does not move on after a failure.
    func pause() {
        wantsPlay = false
        resumeAfterInterruption = false
        player.pause()
        if crossfading { spare.pause() }
        if phase != .ready {
            notice = nil
            updateNowPlaying()
        }
        releaseBackground()
    }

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
        // A seek past the planned mix point leaves the old plan behind.
        if let plan = djPlan, target > plan.startAt { djPlan = nil }
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateNowPlaying() }
        }
    }

    /// Off, shuffle, then smart shuffle (when it is on in the sound settings), then off.
    func toggleShuffle() {
        switch shuffleMode {
        case .off:
            shuffleMode = .on
            if index + 1 < queue.count { queue = Array(queue[...index]) + smartShuffleOrder(items: Array(queue[(index + 1)...]), dj: false, currentBpm: nil) }
        case .on where settings.smartEnabled:
            shuffleMode = .smart
            if index + 1 < queue.count {
                let bpm = current.flatMap { songTempo(id: $0.id) }
                queue = Array(queue[...index]) + smartShuffleOrder(items: Array(queue[(index + 1)...]), dj: settings.dj, currentBpm: bpm)
            }
            fetchRecommendations()
        default:
            shuffleMode = .off
            resetSmart()
        }
        forgetPrepared()
    }

    func cycleRepeat() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
        forgetPrepared()
    }

    // MARK: Speed and sleep timer

    /// A new speed, in steps of 0.05. The change glides over a fifth of a second instead of jumping; the pitch stays
    /// where it was (every item uses the spectral time-pitch algorithm, the one made for music).
    func setSpeed(_ rate: Double) {
        let target = (max(0.5, min(2, rate)) * 20).rounded() / 20
        let from = isPlaying ? Double(player.rate) : speed
        speed = target
        settings.speed = target
        for deck in [player, spare] { deck.defaultRate = Float(target) }
        updateNowPlaying()
        speedTask?.cancel()
        guard isPlaying, !crossfading, from > 0 else { return }
        speedTask = Task { [weak self] in
            for step in 1...8 {
                guard let self, !Task.isCancelled, self.isPlaying else { return }
                self.player.rate = Float(from + (target - from) * Double(step) / 8)
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
        }
    }

    /// Minutes from now (0 turns it off), or the end of the song with `endOfSong`.
    func setSleep(minutes: Int, endOfSong: Bool = false) {
        sleepTask?.cancel()
        sleepFactor = 1
        applyVolume()
        if endOfSong {
            sleep = .endOfSong
            forgetPrepared()
            return
        }
        guard minutes > 0 else { sleep = .off; return }
        let end = Date().addingTimeInterval(TimeInterval(minutes * 60))
        sleep = .at(end)
        sleepTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !Task.isCancelled else { return }
                let remaining = end.timeIntervalSinceNow * 1000
                self.sleepFactor = Float(sleepDim(remainingMs: remaining))
                self.applyVolume()
                if remaining <= 0 {
                    self.pause()
                    self.sleep = .off
                    self.sleepFactor = 1
                    self.applyVolume()
                    Diagnostics.note("Sleep timer ended playback")
                    return
                }
            }
        }
    }

    private func applyVolume() {
        if !crossfading { player.volume = sleepFactor }
    }

    // MARK: Loading

    private func load() {
        guard let song = current else { return }
        reportListening(completed: false)
        wantsPlay = true
        resumeAfterInterruption = false
        holdBackground()
        cancelTransition()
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
        forgetPrepared()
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
        if song.isLocal {
            guard let file = LocalLibrary.shared.fileURL(for: song.id) else {
                fail(String(localized: "This file is no longer on this iPhone"), song: song)
                return
            }
            useLength(LocalLibrary.shared.song(song.id)?.duration)
            start(makeItem(file), song: song, selection: selection, offline: true)
            return
        }
        if !refresh, let file = downloads?.fileURL(for: song.id) {
            useLength(downloads?.lengthSeconds(for: song.id))
            start(makeItem(file), song: song, selection: selection, offline: true)
            return
        }
        do {
            let found = try await Core.audio(for: song.id, refresh: refresh)
            guard token == selection, let url = URL(string: found.url) else { return }
            useLength(found.durationMs.map { Double($0) / 1000 })
            lastStream = url
            start(makeItem(url), song: song, selection: selection, offline: false)
        } catch {
            guard token == selection else { return }
            if let core = error as? CoreError, core == .Cancelled { return }
            var limited = false
            if case .Limited? = error as? CoreError { limited = true }
            fail(Core.message(for: error), song: song, limited: limited)
        }
    }

    /// An item with the equalizer's tap and pitch kept at other speeds.
    private func makeItem(_ url: URL) -> AVPlayerItem {
        let item = AVPlayerItem(url: url)
        item.audioTimePitchAlgorithm = .spectral
        item.preferredForwardBufferDuration = 30
        EqualizerTap.attach(to: item)
        return item
    }

    private func useLength(_ seconds: Double?) {
        guard let seconds, seconds.isFinite, seconds > 1 else { return }
        knownLength = seconds
        clock.duration = seconds
        updateNowPlaying()
    }

    /// Tells the library how far the song got (Listen again, favourite artists, statistics).
    private func reportListening(completed: Bool) {
        guard let (song, furthest) = listening else { return }
        listening = nil
        smart.finished(id: song.id, skipped: !completed)
        library?.recordListening(song, seconds: furthest, duration: duration, skipped: !completed)
    }

    private func start(_ item: AVPlayerItem, song: MediaItem, selection: UUID, offline: Bool) {
        observe(item, song: song, selection: selection)
        player.replaceCurrentItem(with: item)
        player.volume = sleepFactor
        player.defaultRate = Float(speed)
        // Paused while it was loading: the song waits at its start.
        if wantsPlay {
            activateSession()
            player.play()
        }
        began(song, offline: offline)
        if !wantsPlay { updateNowPlaying() }
    }

    /// What every song that starts playing shares: the phase, history, Recently played and smart shuffle.
    private func began(_ song: MediaItem, offline: Bool) {
        phase = .ready
        playingOffline = offline
        listening = (song, 0.0)
        failuresInRow = 0
        history.removeAll { $0.id == song.id }
        history.insert(song, at: 0)
        if history.count > 50 { history.removeLast(history.count - 50) }
        library?.recordPlay(song)
        if shuffleMode == .smart { smartStarted(song) }
        NowPlayingBridge.shared.songStarted(song, recent: history)
        canvas.update(for: song, look: LookStore.shared.current)
    }

    private func fail(_ message: String, song: MediaItem? = nil, limited: Bool = false) {
        phase = .failed(message)
        updateNowPlaying()
        let title = song?.title ?? current?.title ?? ""
        Diagnostics.note("Could not play \u{201C}\(title)\u{201D}: \(message)")
        // Move on after a short notice, unless YouTube asked to wait (then every song would fail the same way)
        // or several songs in a row failed.
        failuresInRow += 1
        guard wantsPlay, !limited, failuresInRow < 3, hasNext else {
            releaseBackground()
            return
        }
        // Nothing plays during the notice: without this iOS may suspend the app before the next song.
        holdBackground()
        let selection = token
        notice = String(localized: "Skipping to the next song\u{2026}")
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard let self, self.token == selection, self.wantsPlay, case .failed = self.phase else { return }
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
        cancelTransition()
        if wantsPlay { holdBackground() }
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
            start(makeItem(file), song: song, selection: selection, offline: false)
        } catch {
            guard token == selection else { return }
            fail(String(localized: "Could not play this song"), song: song)
        }
    }

    private func finished() {
        reportListening(completed: true)
        if sleep == .endOfSong {
            sleep = .off
            pause()
            ended = false
            seek(to: 0)
            return
        }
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
                pause()
                ended = false
                seek(to: 0)
            }
        }
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite, phase == .ready else { return }
        let length = knownLength ?? 0
        clock.elapsed = length > 0 ? min(seconds, length) : seconds
        clock.rate = isPlaying ? speed : 0
        if let current = listening, seconds > current.furthest { listening = (current.song, seconds) }
        if length > 0 { considerTransition(at: seconds, length: length) }
        // The file's audio ends at the real length; AVPlayer would go on playing silence to the length it misread.
        if length > 0, seconds >= length - 0.3, !ended, !crossfading {
            ended = true
            finished()
        }
    }

    private func statusChanged(_ status: AVPlayer.TimeControlStatus) {
        let playing = status != .paused
        // The song sounds: iOS keeps the app awake for it from here on.
        if phase == .ready, player.timeControlStatus == .playing { releaseBackground() }
        guard playing != isPlaying else { return }
        isPlaying = playing
        if !playing { quietSince = Date() }
        clock.rate = playing ? speed : 0
        clock.elapsed = clock.elapsed
        updateNowPlaying()
    }

    private func interrupted(type: AVAudioSession.InterruptionType?, resume: Bool) {
        switch type {
        case .began:
            // iOS has taken the audio session. The song goes on afterwards only if it was playing (or about to).
            sessionActive = false
            let sounding = phase == .loading || (phase == .ready && (isPlaying || Date().timeIntervalSince(quietSince) < 3))
            let goOn = resumeAfterInterruption || (wantsPlay && sounding)
            pause()
            resumeAfterInterruption = goOn
        case .ended:
            if resume, resumeAfterInterruption { self.resume() }
            resumeAfterInterruption = false
        default: break
        }
    }

    /// iOS restarted its media services: every player and the audio session are dead. New ones are made, and the
    /// song goes on from where it was.
    private func mediaServicesReset() {
        Diagnostics.note("iOS restarted its media services")
        let position = elapsed
        let playing = wantsPlay
        sessionActive = false
        cancelTransition()
        itemObservers.removeAll()
        clip.stop()
        let old = [player, spare]
        player = AVPlayer()
        spare = AVPlayer()
        configureDecks()
        bind(player)
        // The old deck must live until `bind` has taken its time observer off.
        withExtendedLifetime(old) {}
        guard current != nil, phase == .ready || phase == .loading else { return }
        load()
        if !playing { pause() }
        guard position > 1 else { return }
        let selection = token
        let loading = loadTask
        Task { [weak self] in
            await loading?.value
            guard let self, self.token == selection, self.phase == .ready else { return }
            self.seek(to: position)
        }
    }

    // MARK: Background time

    /// Asks iOS to keep the app running while no song sounds. One request at a time; it ends when a song plays, the
    /// listener pauses, the player gives up, or iOS says the time is over.
    private func holdBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Next song") { [weak self] in
            Task { @MainActor in self?.releaseBackground() }
        }
    }

    private func releaseBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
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

    // MARK: Crossfade and DJ mix

    /// Where the next song is in the queue: none with Repeat One or the sleep timer at the song's end.
    private var nextIndex: Int? {
        guard repeatMode != .one, sleep != .endOfSong else { return nil }
        if index + 1 < queue.count { return index + 1 }
        return repeatMode == .all && queue.count > 1 ? 0 : nil
    }

    /// The next song a transition may start: none while it must first be found on YouTube Music.
    private var transitionTarget: (index: Int, song: MediaItem)? {
        guard let target = nextIndex, queue[target].isStreamable || queue[target].isLocal else { return nil }
        return (target, queue[target])
    }

    /// Near the end of a song: the next one is prepared, always, and the crossfade or DJ mix starts in its time.
    private func considerTransition(at seconds: Double, length: Double) {
        guard !crossfading else { return }
        let remaining = length - seconds
        let lead = settings.dj ? 95.0 : Double(settings.crossfade) + 45
        if remaining <= lead { matchNext() }
        guard let target = transitionTarget else { return }
        if remaining <= lead { prepareNext(target.song) }
        guard isPlaying, settings.crossfade > 0 || settings.dj else { return }
        if settings.dj, remaining <= 90, length >= 30 { analyse(length: length) }
        if let plan = djPlan, settings.dj, seconds >= plan.startAt, seconds <= plan.startAt + 0.5 {
            beginTransition(plan: plan)
        } else if djPlan == nil, settings.crossfade > 0, remaining <= Double(settings.crossfade), remaining > 0.5 {
            beginTransition(plan: nil)
        }
    }

    /// A Spotify song of a synced list that comes next is found on YouTube Music ahead (the search it needs anyway).
    private func matchNext() {
        guard matchedFor != token, let target = nextIndex, queue[target].needsMatch else { return }
        matchedFor = token
        let selection = token
        let wanted = queue[target]
        Task { [weak self] in
            guard let found = try? await Core.match(wanted) else { return }
            guard let self, self.token == selection, self.queue.indices.contains(target), self.queue[target].id == wanted.id else { return }
            self.queue[target] = found
        }
    }

    /// The next song resolved ahead: preloaded by the core at its background pace, then its relay address (from
    /// the core's cache, no new request), or its saved file.
    private func prepareNext(_ song: MediaItem) {
        guard preparedFor != token else { return }
        preparedFor = token
        let selection = token
        if let file = downloads?.fileURL(for: song.id) {
            prepared = Prepared(song: song, url: file, offline: true, length: downloads?.lengthSeconds(for: song.id))
            return
        }
        if song.isLocal {
            if let file = LocalLibrary.shared.fileURL(for: song.id) { prepared = Prepared(song: song, url: file, offline: true, length: LocalLibrary.shared.song(song.id)?.duration) }
            return
        }
        let overlapping = settings.crossfade > 0 || settings.dj
        Task { [weak self] in
            do {
                try await Core.preload(song.id)
                // Without a transition that is all: `load` then gets the song from the core's cache at once.
                guard overlapping, let self, self.token == selection else { return }
                let found = try await Core.audio(for: song.id)
                guard self.token == selection, let url = URL(string: found.url) else { return }
                self.prepared = Prepared(song: song, url: url, offline: false, length: found.durationMs.map { Double($0) / 1000 })
            } catch {
                Diagnostics.note("Next song not prepared: \(Core.message(for: error))")
            }
        }
    }

    /// DJ mix: the beat of this song's end and of the next song's start, then the plan (or none: a crossfade).
    private func analyse(length: Double) {
        guard analysedFor != token, let source = playingOffline ? player.currentItem.flatMap({ ($0.asset as? AVURLAsset)?.url }) : lastStream, let song = current else { return }
        analysedFor = token
        let selection = token
        let config = djAnalysis()
        Task { [weak self] in
            let tail = await BeatReader.grid(url: source, from: max(0, length - config.tail), length: min(config.tail, length), songID: song.id)
            var waited = 0
            while self?.prepared == nil, waited < 40, self?.token == selection {
                try? await Task.sleep(nanoseconds: 500_000_000)
                waited += 1
            }
            guard let self, self.token == selection, let next = self.prepared else { return }
            let head = await BeatReader.grid(url: next.url, from: 0, length: config.head, songID: next.song.id)
            guard self.token == selection, let tail, let head else { return }
            if let plan = djMixPlan(outGrid: tail, inGrid: head, duration: length), self.elapsed < plan.startAt {
                self.djPlan = plan
                self.djGrids = (tail, head)
                Diagnostics.note("DJ mix planned: \(Int(tail.bpm)) to \(Int(head.bpm)) BPM, \(plan.beats) beats")
            }
        }
    }

    private func beginTransition(plan: MixPlan?) {
        guard let target = transitionTarget, let next = prepared, next.song.id == target.song.id else { return }
        let length = plan?.length ?? Double(settings.crossfade)
        guard length > 0 else { return }
        crossfading = true
        reportListening(completed: true)
        let outgoing = player
        let incoming = spare
        let item = makeItem(next.url)
        // The new selection: everything that follows the song now follows the incoming deck.
        let selection = UUID()
        token = selection
        loadTask?.cancel()
        lyricsTask?.cancel()
        itemObservers.removeAll()
        index = target.index
        ended = false
        refreshed = nil
        attempts = 0
        notice = nil
        lyrics = .idle
        knownLength = next.song.durationSeconds.map(Double.init)
        useLength(next.length)
        lastStream = next.offline ? nil : next.url
        prepared = nil
        djPlan = nil
        let grids = djGrids
        djGrids = nil
        observe(item, song: next.song, selection: selection)
        incoming.volume = 0
        incoming.replaceCurrentItem(with: item)
        let bend = plan.map { Float(speed * $0.ratio) } ?? Float(speed)
        if let plan { incoming.seek(to: CMTime(seconds: plan.inStart, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        incoming.defaultRate = bend
        incoming.play()
        player = incoming
        spare = outgoing
        bind(incoming)
        clock.elapsed = plan?.inStart ?? 0
        began(next.song, offline: next.offline)
        loadArtwork(for: next.song, selection: selection)
        updateNowPlaying()
        if showLyrics { loadLyrics() }
        clip.songChanged(to: next.song)
        transitionTask = Task { [weak self] in
            let steps = max(1, Int(length * 20))
            for step in 0...steps {
                guard let self, !Task.isCancelled else { return }
                let progress = Double(step) / Double(steps)
                let levels = plan != nil ? djFade(progress: progress) : FadeLevels(incoming: sin(progress * .pi / 2), outgoing: cos(progress * .pi / 2))
                incoming.volume = Float(levels.incoming) * self.sleepFactor
                outgoing.volume = Float(levels.outgoing) * self.sleepFactor
                // A second in, the next song's beats are put on the current song's (it is still quiet then).
                if let plan, let grids, step == 20 {
                    let inTime = incoming.currentTime().seconds
                    let offset = djBeatOffset(outTime: outgoing.currentTime().seconds, outGrid: grids.out, outPeriod: plan.outPeriod,
                                              inTime: inTime, inGrid: grids.in, inPeriod: plan.inPeriod)
                    if offset.isFinite, abs(offset) > 0.015, inTime.isFinite {
                        // The callback form, so the fade keeps its pace instead of waiting for the seek.
                        incoming.seek(to: CMTime(seconds: max(0, inTime - offset), preferredTimescale: 600), toleranceBefore: .zero,
                                      toleranceAfter: .zero, completionHandler: { _ in })
                    }
                }
                try? await Task.sleep(nanoseconds: UInt64(length / Double(steps) * 1_000_000_000))
            }
            guard let self, !Task.isCancelled else { return }
            outgoing.pause()
            outgoing.replaceCurrentItem(with: nil)
            outgoing.volume = 1
            self.crossfading = false
            self.applyVolume()
            // The next song eases back to its own tempo once the old one is gone.
            if plan != nil {
                for step in 1...20 {
                    guard !Task.isCancelled else { return }
                    let rate = Double(bend) + (self.speed - Double(bend)) * Double(step) / 20
                    incoming.defaultRate = Float(rate)
                    if self.isPlaying { incoming.rate = Float(rate) }
                    try? await Task.sleep(nanoseconds: 200_000_000)
                }
            }
        }
    }

    /// Stops a running transition (the listener chose another song): the idle deck goes quiet.
    private func cancelTransition() {
        transitionTask?.cancel()
        transitionTask = nil
        if crossfading {
            spare.pause()
            spare.replaceCurrentItem(with: nil)
            spare.volume = 1
            crossfading = false
        }
        player.defaultRate = Float(speed)
        applyVolume()
    }

    /// The queue changed: what was prepared for the next song may not be the next song any more.
    private func forgetPrepared() {
        prepared = nil
        preparedFor = nil
        matchedFor = nil
        analysedFor = nil
        djPlan = nil
        djGrids = nil
    }

    // MARK: Smart shuffle

    /// The playlist's own songs, without smart shuffle's recommendations (desktop `playlistSize`).
    private var playlistSize: Int { queue.filter { !smart.isRecommendation(id: $0.id) }.count }

    /// Desktop `smartStarted`: after enough songs of the playlist a recommendation goes in to play next; the pool is
    /// filled again when fewer than three wait.
    private func smartStarted(_ song: MediaItem) {
        if smart.started(id: song.id, playlistSize: UInt32(playlistSize), share: settings.smartShare) {
            Task { [weak self] in await self?.insertRecommendation() }
        } else if smart.waiting() < 3 {
            fetchRecommendations()
        }
    }

    private func insertRecommendation() async {
        if smart.waiting() == 0 { await fillRecommendations() }
        guard shuffleMode == .smart, current != nil, let found = smart.take(queued: queue.map(\.id)) else { return }
        queue.insert(found, at: index + 1)
        forgetPrepared()
    }

    private func fetchRecommendations() {
        Task { [weak self] in await self?.fillRecommendations() }
    }

    /// Recommendations in the spirit of the playlist (desktop `fillSmartPicks`): the radio of a random song of the
    /// playlist (one catalog request at a time, only for playlists of fifteen songs or more), its first twelve
    /// songs that are not queued already.
    private func fillRecommendations() async {
        guard !recommendationsFetched, shuffleMode == .smart, playlistSize >= 15 else { return }
        let base = queue.filter { $0.isStreamable && !smart.isRecommendation(id: $0.id) }
        guard let seed = base.randomElement() else { return }
        recommendationsFetched = true
        defer { recommendationsFetched = false }
        guard let page = try? await Core.page(for: seed), shuffleMode == .smart else { return }
        let known = Set(queue.map(\.id))
        smart.offer(items: Array(page.shelves.flatMap(\.items).filter { $0.isStreamable && $0.id != seed.id && !known.contains($0.id) }.prefix(12)))
    }

    private func resetSmart() {
        let taken = Set(smart.reset())
        guard !taken.isEmpty, index + 1 < queue.count else { return }
        queue = Array(queue[...index]) + queue[(index + 1)...].filter { !taken.contains($0.id) }
    }

    // MARK: Artwork and lyrics

    private func loadArtwork(for song: MediaItem, selection: UUID) {
        artworkTask?.cancel()
        artwork = nil
        let local = song.isLocal ? LocalLibrary.shared.coverURL(for: song.id) : downloads?.coverURL(for: song.id)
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
            NowPlayingBridge.shared.artworkChanged(image, for: song)
        }
    }

    /// The lyrics; when they are timed by line only, word timing is looked for afterwards (Better Lyrics, then the
    /// Unison community lyrics) and replaces them when it fits.
    func loadLyrics() {
        guard let song = current, lyrics == .idle else { return }
        // A picture for the public shows no words of a real song: made-up lines stand in for them.
        if ScreenshotMode.isActive {
            lyrics = .loaded(Lyrics(lines: [], plain: "These words belong to no song.\nThey stand here for the picture.\n\nA line, and another line,\nand the place where the chorus would be.\n\nThen the second verse,\nas quiet as the first.", instrumental: false))
            return
        }
        lyrics = .loading
        let selection = token
        let length = duration > 0 ? duration : Double(song.durationSeconds ?? 0)
        let artist = song.artists.first ?? song.artistLine
        lyricsTask = Task { [weak self] in
            do {
                let found = try await Core.words(title: song.title, artist: artist, duration: length)
                guard let self, !Task.isCancelled, self.token == selection else { return }
                guard let found else { self.lyrics = .missing; return }
                self.lyrics = .loaded(found)
                guard !found.instrumental, length > 0, !found.lines.contains(where: { !$0.words.isEmpty }) else { return }
                let worded = try? await Core.wordLines(title: song.title, artist: artist, duration: length, videoID: song.isStreamable ? song.id : nil, lyrics: found)
                guard !Task.isCancelled, self.token == selection, let worded, !worded.isEmpty else { return }
                self.lyrics = .loaded(Lyrics(lines: worded, plain: found.plain, instrumental: false))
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
            // A song about to start counts as playing, so the lock screen offers Pause for it.
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying || isStarting ? speed : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: speed,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = Self.nowPlayingArtwork(artwork) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        NowPlayingBridge.shared.update(song: song, isPlaying: isPlaying, elapsed: elapsed, duration: duration)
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

/// Decodes a stretch of a song for DJ mix's beat finder (the desktop's ffmpeg step): the relay's song is fetched
/// whole into Caches (the relay usually has it in memory already), a saved song is read in place, and AVAssetReader
/// turns it into mono samples at the core's rate. Counted from the start, so the fragmented files' misread
/// timing does not matter.
enum BeatReader {
    static func grid(url: URL, from: Double, length: Double, songID: String) async -> BeatGrid? {
        let rate = djAnalysis().sampleRate
        let file: URL
        var temporary: URL?
        if url.isFileURL {
            file = url
        } else {
            guard let result = try? await URLSession.shared.download(from: url),
                  (result.1 as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false else { return nil }
            let downloaded = result.0
            let moved = FileManager.default.temporaryDirectory.appendingPathComponent("beat-\(UUID().uuidString).m4a")
            guard (try? FileManager.default.moveItem(at: downloaded, to: moved)) != nil else { return nil }
            file = moved
            temporary = moved
        }
        defer { if let temporary { try? FileManager.default.removeItem(at: temporary) } }
        let samples = await Task.detached(priority: .utility) { BeatReader.decode(file, rate: rate, from: from, length: length) }.value
        guard let samples, samples.count > Int(rate * 4) else { return nil }
        return beatGrid(samples: samples, from: from, songId: songID)
    }

    fileprivate static func decode(_ file: URL, rate: Double, from: Double, length: Double) -> [Float]? {
        let asset = AVURLAsset(url: file)
        guard let track = asset.tracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ])
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        let first = Int(from * rate), last = Int((from + length) * rate)
        var samples: [Float] = []
        samples.reserveCapacity(max(0, last - first))
        var position = 0
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let bytes = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: bytes / MemoryLayout<Float>.size)
            let status = chunk.withUnsafeMutableBytes { raw in CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes, destination: raw.baseAddress!) }
            guard status == kCMBlockBufferNoErr else { break }
            let start = position, end = position + chunk.count
            if end > first, start < last { samples.append(contentsOf: chunk[max(0, first - start)..<min(chunk.count, last - start)]) }
            position = end
            if position >= last { reader.cancelReading(); break }
        }
        return samples
    }
}
