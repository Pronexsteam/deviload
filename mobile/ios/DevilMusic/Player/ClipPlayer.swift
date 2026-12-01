import AVFoundation
import Combine
import SwiftUI

/// The song's music video in the full player, as YouTube Music's Song | Video switch: muted, the picture only,
/// while the audio keeps playing from its own stream.
///
/// The picture comes from YouTube's HLS playlist (`ClipStream.hlsUrl`), which AVPlayer plays natively with
/// correct timing. The earlier source, the picture-only DASH MP4 served progressively through the local relay,
/// stayed black on the phone: those fragmented files have no sample index in their header (the same quirk that
/// doubles the audio's length), so AVPlayer could not seek in them, and the exact seeks of the sync loop, repeated
/// while each one was still buffering, never let a frame through. An MP4 through the relay (the progressive file
/// with sound, else the picture-only one) is kept only as the fallback when the playlist fails.
///
/// The video follows the audio's clock: it jumps to the audio's time when shown and after a seek, and is corrected
/// when it drifts by more than a quarter second (never while a seek is still running or the video is buffering).
/// It pauses when the player closes or the app goes to the background. What happens is written to the app log.
@MainActor
final class ClipPlayer: ObservableObject {
    enum State: Equatable {
        case off, finding, loading, playing, none, failed(String)
        var isFailure: Bool { if case .failed = self { return true } else { return false } }
    }
    enum Mode: Equatable { case song, video }
    /// Whether the current song has a video, for the switch (found when the full player shows the song).
    enum Availability: Equatable { case unknown, checking, available, none }

    @Published private(set) var state: State = .off
    /// Whether the video has its first picture (until then the cover shows under a spinner).
    @Published private(set) var ready = false
    @Published private(set) var mode: Mode = .song
    @Published private(set) var availability: Availability = .unknown
    /// A short line under the switch ("No video for this song"), shown for a moment.
    @Published private(set) var hint: String?
    @Published var fullScreen = false
    let video = AVPlayer()

    private weak var player: PlayerModel?
    private var songID: String?
    private var videoID: String?
    private var address: String?
    private var task: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private var hintTask: Task<Void, Never>?
    private var watchers: Set<AnyCancellable> = []
    private var itemWatchers: Set<AnyCancellable> = []
    private var lastSeek = Date.distantPast
    private var seeking = false
    /// Whether the full player is on screen with the app in front (set by the full player).
    private var visible = false
    private var usingFallback = false
    /// The video ids found per song in this session (nil: the song has none).
    private var found: [String: String?] = [:]

    var isOn: Bool { mode == .video }

    init() {
        video.isMuted = true
        video.automaticallyWaitsToMinimizeStalling = true
        video.preventsDisplaySleepDuringVideoPlayback = false
        video.allowsExternalPlayback = false
        video.audiovisualBackgroundPlaybackPolicy = .pauses
    }

    // MARK: The switch

    /// The listener chose Song or Video.
    func select(_ mode: Mode, for player: PlayerModel) {
        guard mode != self.mode else { return }
        if mode == .song { stop(); return }
        guard player.current?.isStreamable == true else { showHint(String(localized: "No video for this song")); return }
        if availability == .none { showHint(String(localized: "No video for this song")); return }
        show(for: player)
    }

    func toggle(for player: PlayerModel) { select(isOn ? .song : .video, for: player) }

    /// Finds out whether the song has a video, so the switch can say so before it is tapped. One lookup per song
    /// (the paired video is known at once; otherwise one video search, remembered by the core).
    func check(_ song: MediaItem?) {
        checkTask?.cancel()
        guard let song, song.isStreamable else { availability = song == nil ? .unknown : .none; return }
        if let known = found[song.id] { availability = known == nil ? .none : .available; return }
        availability = .checking
        checkTask = Task { [weak self] in
            // Only for a song the listener stays on.
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            do {
                let id = try await Core.clipID(for: song)
                guard let self, !Task.isCancelled else { return }
                self.found[song.id] = .some(id)
                if self.player?.current?.id ?? song.id == song.id { self.availability = id == nil ? .none : .available }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.availability = .unknown
            }
        }
    }

    private func showHint(_ text: String) {
        Haptics.soft()
        hintTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { hint = text }
        hintTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.3)) { self?.hint = nil }
        }
    }

    // MARK: Showing the video

    func show(for player: PlayerModel) {
        self.player = player
        guard let song = player.current else { return }
        mode = .video
        watchers.removeAll()
        player.clock.$elapsed
            .sink { [weak self] seconds in Task { @MainActor [weak self] in self?.follow(seconds) } }
            .store(in: &watchers)
        player.$isPlaying
            .sink { [weak self] playing in Task { @MainActor [weak self] in self?.playingChanged(playing) } }
            .store(in: &watchers)
        player.$speed
            .sink { [weak self] _ in Task { @MainActor [weak self] in self?.matchRate() } }
            .store(in: &watchers)
        load(song)
    }

    /// The player moved to another song.
    func songChanged(to song: MediaItem) {
        if isOn, song.id != songID { load(song) }
        if visible { check(song) }
    }

    func stop() {
        task?.cancel()
        watchers.removeAll()
        itemWatchers.removeAll()
        video.pause()
        video.replaceCurrentItem(with: nil)
        release()
        songID = nil
        videoID = nil
        ready = false
        state = .off
        mode = .song
        fullScreen = false
    }

    /// The player sheet closed or the app went to the background: the picture stops, the audio goes on.
    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible {
            check(player?.current)
            if state == .playing, player?.isPlaying == true { align(); playVideo() }
        } else {
            video.pause()
        }
    }

    /// Remembers the player for the availability check before the first show.
    func attach(_ player: PlayerModel) { self.player = player }

    private func load(_ song: MediaItem) {
        task?.cancel()
        itemWatchers.removeAll()
        video.replaceCurrentItem(with: nil)
        release()
        songID = song.id
        videoID = nil
        usingFallback = false
        ready = false
        state = .finding
        task = Task { [weak self] in
            do {
                let id: String?
                if let known = self?.found[song.id] { id = known } else { id = try await Core.clipID(for: song) }
                guard let self, self.songID == song.id, !Task.isCancelled else { return }
                self.found[song.id] = .some(id)
                guard let id else {
                    self.availability = .none
                    self.state = .none
                    Diagnostics.note("No video for \u{201C}\(song.title)\u{201D}")
                    // As YouTube Music: back to the song, with a word why.
                    self.stop()
                    self.showHint(String(localized: "No video for this song"))
                    return
                }
                self.availability = .available
                self.videoID = id
                self.state = .loading
                let clip = try await Core.clip(id)
                guard self.songID == song.id, !Task.isCancelled else {
                    if let url = clip.url { releaseClip(url: url) }
                    return
                }
                if let hls = clip.hlsUrl.flatMap(URL.init(string:)) {
                    let asset = AVURLAsset(url: hls, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": clip.userAgent]])
                    self.play(AVPlayerItem(asset: asset), song: song, source: "HLS")
                } else if let address = clip.url, let url = URL(string: address) {
                    self.address = address
                    self.usingFallback = true
                    self.play(AVPlayerItem(url: url), song: song, source: "MP4 \(clip.width)\u{00D7}\(clip.height)")
                } else {
                    self.state = .failed(String(localized: "The video could not be shown"))
                }
            } catch {
                guard let self, self.songID == song.id else { return }
                self.state = .failed(Core.message(for: error))
                Diagnostics.note("No video for \u{201C}\(song.title)\u{201D}: \(Core.message(for: error))")
            }
        }
    }

    /// Puts an item on the video player and watches it: ready, failed, stalled, and the first picture.
    private func play(_ item: AVPlayerItem, song: MediaItem, source: String) {
        itemWatchers.removeAll()
        // Sharp enough for the phone, light on its battery and data.
        item.preferredMaximumResolution = CGSize(width: 1280, height: 720)
        item.preferredForwardBufferDuration = 8
        let selection = song.id
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] status in
                let error = item?.error.map { ($0 as NSError).localizedDescription + " (\(($0 as NSError).domain) \(($0 as NSError).code))" }
                Task { @MainActor [weak self] in self?.statusChanged(status, error: error, song: song, selection: selection, source: source) }
            }
            .store(in: &itemWatchers)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                let error = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError)?.localizedDescription ?? "unknown"
                Task { @MainActor [weak self] in self?.failed(song: song, selection: selection, source: source, reason: error) }
            }
            .store(in: &itemWatchers)
        NotificationCenter.default.publisher(for: AVPlayerItem.newErrorLogEntryNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak item] _ in
                guard let entry = item?.errorLog()?.events.last else { return }
                // The comment may name the segment's address: words with "://" are left out.
                let comment = (entry.errorComment ?? "").split(separator: " ").filter { !$0.contains("://") }.joined(separator: " ")
                Diagnostics.note("Video \(source) error log: \(entry.errorStatusCode) \(entry.errorDomain) \(comment)")
            }
            .store(in: &itemWatchers)
        ready = false
        video.replaceCurrentItem(with: item)
        state = .playing
        align()
        if visible, player?.isPlaying == true { playVideo() }
        Diagnostics.note("Video for \u{201C}\(song.title)\u{201D} opening (\(source))")
        // A playlist that never gets ready is a failure too.
        Task { [weak self, weak item] in
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            guard let self, let item, self.video.currentItem === item, item.status != .readyToPlay else { return }
            self.failed(song: song, selection: selection, source: source, reason: "not ready after 15 s")
        }
    }

    private func statusChanged(_ status: AVPlayerItem.Status, error: String?, song: MediaItem, selection: String, source: String) {
        guard songID == selection else { return }
        switch status {
        case .readyToPlay:
            let size = video.currentItem?.presentationSize ?? .zero
            Diagnostics.note("Video for \u{201C}\(song.title)\u{201D} ready (\(source), \(Int(size.width))\u{00D7}\(Int(size.height)))")
            ready = true
            align()
            if visible, player?.isPlaying == true { playVideo() }
        case .failed:
            failed(song: song, selection: selection, source: source, reason: error ?? "unknown")
        default:
            break
        }
    }

    /// The HLS playlist failed: the MP4 through the relay, from the sources already found (no new request).
    /// The MP4 failed too: the reason under the cover.
    private func failed(song: MediaItem, selection: String, source: String, reason: String) {
        guard songID == selection, state == .playing else { return }
        Diagnostics.note("Video for \u{201C}\(song.title)\u{201D} failed (\(source)): \(reason)")
        itemWatchers.removeAll()
        video.replaceCurrentItem(with: nil)
        if !usingFallback, let id = videoID, let clip = try? Core.clipFile(id), let address = clip.url, let url = URL(string: address) {
            usingFallback = true
            self.address = address
            play(AVPlayerItem(url: url), song: song, source: "MP4 \(clip.width)\u{00D7}\(clip.height)")
            return
        }
        release()
        state = .failed(String(localized: "The video could not be shown"))
    }

    private func release() {
        if let address { releaseClip(url: address) }
        address = nil
    }

    private func playVideo() {
        guard let player else { return }
        video.rate = Float(player.speed)
    }

    private func matchRate() {
        guard state == .playing, visible, video.rate != 0, let player else { return }
        video.rate = Float(player.speed)
    }

    private func playingChanged(_ playing: Bool) {
        guard state == .playing, visible else { return }
        if playing { align(); playVideo() } else { video.pause() }
    }

    /// Keeps the picture on the audio's time: a jump after a seek, a correction past a quarter second of drift.
    /// Only while the video really plays (not buffering, no seek running) and at most every two seconds, so a
    /// video still loading after a jump is not jumped again.
    private func follow(_ seconds: Double) {
        guard state == .playing, visible, !seeking, video.currentItem?.status == .readyToPlay else { return }
        let drift = video.currentTime().seconds - seconds
        guard !drift.isFinite || abs(drift) > 0.25 else { return }
        let buffering = video.timeControlStatus != .playing && player?.isPlaying == true
        if abs(drift) > 2 || (!buffering && Date().timeIntervalSince(lastSeek) > 2) { align() }
    }

    private func align() {
        guard let player, video.currentItem != nil, !seeking else { return }
        lastSeek = Date()
        seeking = true
        // A small tolerance lets AVPlayer land on a nearby frame at once instead of decoding to the exact one.
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        video.seek(to: CMTime(seconds: player.elapsed, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor [weak self] in self?.seeking = false }
        }
    }
}

/// An AVPlayerLayer for a SwiftUI view: the layer is the view's own, so it always has the view's size.
struct VideoLayerView: UIViewRepresentable {
    let player: AVPlayer
    var fill = true

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateUIView(_ view: PlayerLayerView, context: Context) {
        if view.playerLayer.player !== player { view.playerLayer.player = player }
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }

    static func dismantleUIView(_ view: PlayerLayerView, coordinator: ()) {
        view.playerLayer.player = nil
    }

    final class PlayerLayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// The music video big: full screen in portrait, filling the screen (a double tap shows it whole instead), and
/// turned on its side only when the iPhone itself is held sideways (the app stays portrait, so the picture follows
/// the device's own orientation). A swipe down closes it.
struct ClipFullScreen: View {
    @ObservedObject var clip: ClipPlayer
    /// 0 upright; 90 or -90 while the phone is held sideways.
    @State private var turn: Double = 0
    @State private var fill = true
    @State private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            let sideways = turn != 0
            VideoLayerView(player: clip.video, fill: sideways ? false : fill)
                .frame(width: sideways ? geometry.size.height : geometry.size.width,
                       height: sideways ? geometry.size.width : geometry.size.height)
                .rotationEffect(.degrees(turn))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .offset(x: turn == 0 ? 0 : (turn > 0 ? -1 : 1) * max(0, downward), y: turn == 0 ? max(0, downward) : 0)
        .opacity(1 - min(0.4, max(0, downward) / 600))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 10)
            .onChanged { value in drag = value.translation }
            .onEnded { _ in
                if downward > 110 { clip.fullScreen = false } else { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { drag = .zero } }
            })
        .onTapGesture(count: 2) {
            guard turn == 0 else { return }
            withAnimation(.easeInOut(duration: 0.25)) { fill.toggle() }
        }
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            follow(animated: false)
        }
        .onDisappear { UIDevice.current.endGeneratingDeviceOrientationNotifications() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in follow(animated: true) }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .environment(\.colorScheme, .dark)
        .accessibilityElement()
        .accessibilityLabel(Text("Video"))
        .accessibilityAction(.escape) { clip.fullScreen = false }
    }

    /// How far the finger moved toward the floor: down the screen upright, across it while the phone is sideways.
    private var downward: CGFloat {
        if turn == 0 { return drag.height }
        // Held with its top to the left (the picture turned clockwise), the floor is toward the screen's left edge.
        return turn > 0 ? -drag.width : drag.width
    }

    private func follow(animated: Bool) {
        let next: Double
        switch UIDevice.current.orientation {
        case .landscapeLeft: next = 90
        case .landscapeRight: next = -90
        case .portrait: next = 0
        default: return
        }
        guard next != turn else { return }
        if animated { withAnimation(.easeInOut(duration: 0.35)) { turn = next } } else { turn = next }
    }
}

/// Lines for the owner to read on the phone (Files app, Devil Music, devil-music-log.txt): what failed and why.
/// Song titles and reasons only: no ids, addresses, cookies or tokens. The file keeps its last 300 lines.
enum Diagnostics {
    private static let queue = DispatchQueue(label: "devil-music-log")

    static func note(_ line: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        queue.async {
            guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let file = folder.appendingPathComponent("devil-music-log.txt")
            var lines = (try? String(contentsOf: file, encoding: .utf8))?.components(separatedBy: "\n").filter { !$0.isEmpty } ?? []
            lines.append("\(stamp) \(line)")
            if lines.count > 300 { lines.removeFirst(lines.count - 300) }
            try? (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        }
    }
}
