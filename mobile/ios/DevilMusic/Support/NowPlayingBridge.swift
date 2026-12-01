import SwiftUI
import UIKit
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

/// Tells the home-screen widget and the Live Activity what plays. The widget reads a file in the App Group
/// container (written only when the signer granted one, see `SharedNowPlaying`); the Live Activity needs no group:
/// the app starts it (only possible while the app is in front) and updates it on each song and each pause. Its
/// progress is drawn by the system from the start time, so nothing is sent every second.
@MainActor
final class NowPlayingBridge {
    static let shared = NowPlayingBridge()

    /// Settings: whether the Live Activity shows (on by default).
    static var liveActivityEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "liveActivity") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "liveActivity") }
    }

    private var song: MediaItem?
    private var recent: [SharedSong] = []
    private var isPlaying = false
    private var lastState: (playing: Bool, elapsed: Double, duration: Double, id: String)?
    private var reloadTask: Task<Void, Never>?

    func songStarted(_ song: MediaItem, recent history: [MediaItem]) {
        guard !ScreenshotMode.isActive else { return }
        self.song = song
        recent = history.prefix(8).map { SharedSong(id: $0.id, title: $0.title, artist: $0.artistLine) }
        if let cover = SharedNowPlaying.coverURL { try? FileManager.default.removeItem(at: cover) }
        writeShared()
    }

    func artworkChanged(_ image: UIImage, for song: MediaItem) {
        guard !ScreenshotMode.isActive, song.id == self.song?.id, let url = SharedNowPlaying.coverURL else { return }
        Task.detached(priority: .utility) {
            let side: CGFloat = 300
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side))
            let small = renderer.jpegData(withCompressionQuality: 0.8) { _ in image.draw(in: CGRect(x: 0, y: 0, width: side, height: side)) }
            try? small.write(to: url, options: .atomic)
            await MainActor.run { NowPlayingBridge.shared.reloadWidgets() }
        }
    }

    func update(song: MediaItem, isPlaying: Bool, elapsed: Double, duration: Double) {
        guard !ScreenshotMode.isActive else { return }
        let changed = lastState.map { $0.playing != isPlaying || $0.id != song.id || abs($0.duration - duration) > 1 || abs($0.elapsed - elapsed) > 3 && !isPlaying } ?? true
        guard changed else { return }
        lastState = (isPlaying, elapsed, duration, song.id)
        if self.isPlaying != isPlaying {
            self.isPlaying = isPlaying
            writeShared()
        }
        updateActivity(song: song, isPlaying: isPlaying, elapsed: elapsed, duration: duration)
    }

    private func writeShared() {
        let shared = SharedNowPlaying(song: song.map { SharedSong(id: $0.id, title: $0.title, artist: $0.artistLine) }, isPlaying: isPlaying, recent: recent, updated: Date())
        shared.write()
        reloadWidgets()
    }

    /// At most one reload a second: WidgetKit budgets them.
    private func reloadWidgets() {
        reloadTask?.cancel()
        reloadTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: Live Activity

    private func updateActivity(song: MediaItem, isPlaying: Bool, elapsed: Double, duration: Double) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.1, *) else { return }
        guard Self.liveActivityEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { endActivity(); return }
        let state = NowPlayingAttributes.ContentState(
            title: song.title, artist: song.artistLine, isPlaying: isPlaying,
            startedAt: isPlaying ? Date().addingTimeInterval(-elapsed) : nil, duration: duration, elapsed: elapsed)
        let running = Activity<NowPlayingAttributes>.activities.first
        let inFront = UIApplication.shared.applicationState == .active
        do {
            if #available(iOS 16.2, *) {
                let content = ActivityContent(state: state, staleDate: nil)
                if let running { Task { await running.update(content) } } else if inFront {
                    _ = try Activity.request(attributes: NowPlayingAttributes(), content: content, pushType: nil)
                }
            } else {
                if let running { Task { await running.update(using: state) } } else if inFront {
                    _ = try Activity.request(attributes: NowPlayingAttributes(), contentState: state, pushType: nil)
                }
            }
        } catch {
            Diagnostics.note("Live Activity not started: \(error.localizedDescription)")
        }
        #endif
    }

    /// Ends the Live Activity (turned off in Settings, or the app is closing).
    func endActivity() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.1, *) else { return }
        for activity in Activity<NowPlayingAttributes>.activities {
            Task { await activity.end(dismissalPolicy: .immediate) }
        }
        #endif
    }
}
