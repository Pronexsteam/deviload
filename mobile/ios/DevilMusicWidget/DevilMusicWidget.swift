import SwiftUI
import WidgetKit

/// Devil Music's home-screen widget: the song playing and the songs before it. It reads what the app shares in the
/// App Group container (`SharedNowPlaying`); without a granted group (see that file) it shows a placeholder that
/// opens the app. The Lock Screen keeps the system's own Now Playing controls (no Live Activity).
@main
struct DevilMusicWidgets: WidgetBundle {
    var body: some Widget {
        NowPlayingWidget()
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

private let devilRed = Color(red: 0.953, green: 0.192, blue: 0.290)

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
                Image("DevilMusicMark").resizable().scaledToFit().frame(width: 52, height: 52)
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
                Image("DevilMusicMark").resizable().scaledToFill()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// The widget background: the system's container background on iOS 17, a plain dark fill before.
private struct WidgetBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.containerBackground(for: .widget) { Color(red: 0.063, green: 0.043, blue: 0.051) }
        } else {
            content.padding().background(Color(red: 0.063, green: 0.043, blue: 0.051))
        }
    }
}
