import ActivityKit
import SwiftUI
import WidgetKit

/// Devil Music's home-screen widget (now playing, recently played) and the Live Activity of the song playing.
/// The widget reads what the app shares in the App Group container (`SharedNowPlaying`); without a granted group
/// (see that file) it shows a placeholder that opens the app.
@main
struct DevilMusicWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
        NowPlayingLiveActivity()
    }
}

struct NowPlayingEntry: TimelineEntry {
    let date: Date
    let shared: SharedNowPlaying?
    let cover: UIImage?
}

struct NowPlayingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPlayingEntry {
        NowPlayingEntry(date: Date(), shared: SharedNowPlaying(song: SharedSong(id: "", title: "Devil Music", artist: ""), isPlaying: false, recent: [], updated: Date()), cover: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPlayingEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPlayingEntry>) -> Void) {
        // The app reloads the widget when the song changes; otherwise once an hour is plenty.
        completion(Timeline(entries: [entry()], policy: .after(Date().addingTimeInterval(3600))))
    }

    private func entry() -> NowPlayingEntry {
        let cover = SharedNowPlaying.coverURL.flatMap { try? Data(contentsOf: $0) }.flatMap(UIImage.init(data:))
        return NowPlayingEntry(date: Date(), shared: SharedNowPlaying.read(), cover: cover)
    }
}

struct NowPlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DevilMusicNowPlaying", provider: NowPlayingProvider()) { entry in
            NowPlayingWidgetView(entry: entry)
        }
        .configurationDisplayName("Devil Music")
        .description("The song playing and the songs before it.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

private let devilRed = Color(red: 1, green: 0.176, blue: 0.333)

struct NowPlayingWidgetView: View {
    let entry: NowPlayingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(URL(string: "devilmusic://player"))
            .modifier(WidgetBackground())
    }

    @ViewBuilder
    private var content: some View {
        if let song = entry.shared?.song {
            if family == .systemMedium {
                HStack(spacing: 14) {
                    cover.frame(width: 110, height: 110)
                    VStack(alignment: .leading, spacing: 6) {
                        state
                        Text(verbatim: song.title).font(.headline).foregroundStyle(.white).lineLimit(2)
                        Text(verbatim: song.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        Spacer(minLength: 0)
                        if let earlier = entry.shared?.recent.dropFirst().first {
                            Text("Before: \(earlier.title)").font(.caption2).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    cover.frame(width: 64, height: 64)
                    Spacer(minLength: 0)
                    Text(verbatim: song.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(2)
                    Text(verbatim: song.artist).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "music.note").font(.title).foregroundStyle(devilRed)
                Text("Open Devil Music").font(.footnote.weight(.semibold)).foregroundStyle(.white).multilineTextAlignment(.center)
            }
        }
    }

    private var state: some View {
        Label(entry.shared?.isPlaying == true ? "Playing" : "Paused", systemImage: entry.shared?.isPlaying == true ? "waveform" : "pause.fill")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(devilRed)
    }

    private var cover: some View {
        Group {
            if let image = entry.cover {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The widget background: the system's container background on iOS 17, a plain dark fill before.
private struct WidgetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color(red: 0.08, green: 0.06, blue: 0.07) }
        } else {
            content.padding().background(Color(red: 0.08, green: 0.06, blue: 0.07))
        }
    }
}

// MARK: Live Activity

struct NowPlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: NowPlayingAttributes.self) { context in
            LockScreenActivity(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.75))
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "devilmusic://player"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ActivityCover().frame(width: 44, height: 44)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: context.state.title).font(.headline).lineLimit(1)
                        Text(verbatim: context.state.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ActivityProgress(state: context.state)
                }
            } compactLeading: {
                Image(systemName: context.state.isPlaying ? "waveform" : "pause.fill").foregroundStyle(devilRed)
            } compactTrailing: {
                Text(verbatim: context.state.title).font(.caption2).lineLimit(1).frame(maxWidth: 64)
            } minimal: {
                Image(systemName: "music.note").foregroundStyle(devilRed)
            }
            .widgetURL(URL(string: "devilmusic://player"))
        }
    }
}

private struct LockScreenActivity: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        HStack(spacing: 12) {
            ActivityCover().frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: state.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                Text(verbatim: state.artist).font(.subheadline).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                ActivityProgress(state: state)
            }
            Image(systemName: state.isPlaying ? "waveform" : "pause.fill")
                .font(.title3)
                .foregroundStyle(devilRed)
        }
        .padding(14)
    }
}

/// The progress, drawn by the system from the start time while playing; still while paused.
private struct ActivityProgress: View {
    let state: NowPlayingAttributes.ContentState

    var body: some View {
        if let start = state.startedAt, state.duration > 0, state.isPlaying {
            ProgressView(timerInterval: start...start.addingTimeInterval(state.duration), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                .tint(devilRed)
        } else {
            ProgressView(value: state.duration > 0 ? min(1, state.elapsed / state.duration) : 0)
                .tint(devilRed)
        }
    }
}

/// The cover the app shared, when there is a group container; a note otherwise.
private struct ActivityCover: View {
    var body: some View {
        Group {
            if let url = SharedNowPlaying.coverURL, let data = try? Data(contentsOf: url), let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
