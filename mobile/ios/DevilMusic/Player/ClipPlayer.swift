import AVFoundation
import Combine
import SwiftUI

/// The song's music video in the full player, as desktop Devil Music shows YouTube Music clips: muted, the picture
/// only, while the audio keeps playing from its own stream. The video follows the audio's clock: it jumps to the
/// audio's time when shown and after a seek, and is corrected when it drifts by more than a quarter second.
/// It pauses when the player closes or the app goes to the background.
@MainActor
final class ClipPlayer: ObservableObject {
    enum State: Equatable { case off, finding, loading, playing, none, failed(String) }

    @Published private(set) var state: State = .off
    @Published var fullScreen = false
    let video = AVPlayer()

    private weak var player: PlayerModel?
    private var songID: String?
    private var address: String?
    private var task: Task<Void, Never>?
    private var watchers: Set<AnyCancellable> = []
    private var lastSeek = Date.distantPast
    private var visible = true

    var isOn: Bool { state != .off }

    init() {
        video.isMuted = true
        video.automaticallyWaitsToMinimizeStalling = true
        video.preventsDisplaySleepDuringVideoPlayback = false
    }

    func toggle(for player: PlayerModel) {
        if isOn { stop() } else { show(for: player) }
    }

    func show(for player: PlayerModel) {
        self.player = player
        guard let song = player.current else { return }
        watchers.removeAll()
        player.clock.$elapsed
            .sink { [weak self] seconds in Task { @MainActor [weak self] in self?.follow(seconds) } }
            .store(in: &watchers)
        player.$isPlaying
            .sink { [weak self] playing in Task { @MainActor [weak self] in self?.playingChanged(playing) } }
            .store(in: &watchers)
        load(song)
    }

    /// The player moved to another song while the video is shown.
    func songChanged(to song: MediaItem) {
        guard isOn, song.id != songID else { return }
        load(song)
    }

    func stop() {
        task?.cancel()
        watchers.removeAll()
        video.pause()
        video.replaceCurrentItem(with: nil)
        release()
        songID = nil
        state = .off
        fullScreen = false
    }

    /// The player sheet closed or the app went to the background: the picture stops, the audio goes on.
    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible {
            if state == .playing, player?.isPlaying == true { align(force: true); video.play() }
        } else {
            video.pause()
        }
    }

    private func load(_ song: MediaItem) {
        task?.cancel()
        video.replaceCurrentItem(with: nil)
        release()
        songID = song.id
        state = .finding
        task = Task { [weak self] in
            do {
                guard let video = try await Core.clipID(for: song) else {
                    if self?.songID == song.id { self?.state = .none }
                    return
                }
                guard let self, self.songID == song.id, !Task.isCancelled else { return }
                self.state = .loading
                let clip = try await Core.clip(video)
                guard self.songID == song.id, !Task.isCancelled, let url = URL(string: clip.url) else {
                    releaseClip(url: clip.url)
                    return
                }
                self.address = clip.url
                self.video.replaceCurrentItem(with: AVPlayerItem(url: url))
                self.state = .playing
                self.align(force: true)
                if self.visible, self.player?.isPlaying == true { self.video.play() }
                Diagnostics.note("Video shown for \u{201C}\(song.title)\u{201D} (\(clip.width)\u{00D7}\(clip.height))")
            } catch {
                guard let self, self.songID == song.id else { return }
                self.state = .failed(Core.message(for: error))
                Diagnostics.note("No video for \u{201C}\(song.title)\u{201D}: \(Core.message(for: error))")
            }
        }
    }

    private func release() {
        if let address { releaseClip(url: address) }
        address = nil
    }

    private func playingChanged(_ playing: Bool) {
        guard state == .playing, visible else { return }
        if playing { align(force: true); video.play() } else { video.pause() }
    }

    /// Keeps the picture on the audio's time: a jump after a seek, a correction past a quarter second of drift
    /// (not more often than every second and a half, so a video still buffering after a jump is not jumped again).
    private func follow(_ seconds: Double) {
        guard state == .playing, visible, video.currentItem?.status == .readyToPlay else { return }
        let drift = video.currentTime().seconds - seconds
        guard !drift.isFinite || abs(drift) > 0.25 else { return }
        if abs(drift) > 2 || Date().timeIntervalSince(lastSeek) > 1.5 { align(force: true) }
    }

    private func align(force: Bool) {
        guard let player, video.currentItem != nil else { return }
        lastSeek = Date()
        video.seek(to: CMTime(seconds: player.elapsed, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

/// An AVPlayerLayer for a SwiftUI view.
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
        view.playerLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
    }

    final class PlayerLayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// The music video full screen, turned on its side to fill the phone held landscape. A tap closes it.
struct ClipFullScreen: View {
    @ObservedObject var clip: ClipPlayer

    var body: some View {
        GeometryReader { geometry in
            VideoLayerView(player: clip.video, fill: false)
                .frame(width: geometry.size.height, height: geometry.size.width)
                .rotationEffect(.degrees(90))
                .position(x: geometry.size.width / 2, y: geometry.size.height / 2)
        }
        .background(Color.black)
        .ignoresSafeArea()
        .overlay(alignment: .topTrailing) {
            Button { clip.fullScreen = false } label: {
                Image(systemName: "xmark")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .floatingSurface(cornerRadius: 20)
            }
            .padding(16)
            .accessibilityLabel(Text("Close"))
        }
        .onTapGesture { clip.fullScreen = false }
        .statusBarHidden()
        .environment(\.colorScheme, .dark)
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
