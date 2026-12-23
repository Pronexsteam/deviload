import SwiftUI

/// Full-screen lyrics in the player: the current line large and bold, its words lighting up as they are sung
/// (word timing from lrclib, Better Lyrics or Unison) and a thin coloured line filling over the line's length;
/// the other lines dim and slightly soft. The current line stays near the upper third; a tap on a line seeks to
/// it, a long press makes a lyric card to share.
struct LyricsPanel: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var looks = LookStore.shared
    var share: (LyricLine) -> Void = { _ in }

    var body: some View {
        Group {
            switch player.lyrics {
            case .idle, .loading:
                ProgressView().tint(.white)
            case .missing:
                note("No lyrics for this song")
            case .failed:
                note("Lyrics are unavailable right now")
            case .loaded(let lyrics):
                if lyrics.instrumental {
                    note("Instrumental")
                } else if lyrics.lines.isEmpty {
                    ScrollView(showsIndicators: false) {
                        Text(lyrics.plain ?? "")
                            .font(.title3.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 24)
                    }
                } else {
                    synced(lyrics.lines)
                }
            }
        }
        .onAppear { player.loadLyrics() }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white.opacity(0.6))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func synced(_ lines: [LyricLine]) -> some View {
        let active = lines.lastIndex { $0.start <= clock.elapsed + 0.15 }
        return ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: looks.current.lyricAlignment == .center ? .center : .leading, spacing: 26 * looks.current.lyricScale) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { position, line in
                        row(line, at: position, active: active, lines: lines)
                            .id(position)
                            .contentShape(Rectangle())
                            .onTapGesture { player.seek(to: line.start) }
                            .onLongPressGesture { Haptics.soft(); share(line) }
                    }
                }
                .padding(.top, 40)
                .padding(.bottom, 360)
            }
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                         .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))
            .onChange(of: active) { position in
                guard let position else { return }
                withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { proxy.scrollTo(position, anchor: UnitPoint(x: 0.5, y: 0.22)) }
            }
            .onAppear {
                if let active { proxy.scrollTo(active, anchor: UnitPoint(x: 0.5, y: 0.22)) }
            }
        }
    }

    @ViewBuilder
    private func row(_ line: LyricLine, at position: Int, active: Int?, lines: [LyricLine]) -> some View {
        let text = line.text.trimmingCharacters(in: .whitespaces).isEmpty ? "\u{266A}" : line.text
        if position == active {
            let next = lines.indices.contains(position + 1) ? lines[position + 1].start : nil
            ActiveLyricLine(line: line, end: line.end ?? next ?? line.start + 4, clock: clock, look: looks.current)
                .transition(.opacity)
        } else {
            let distance = Double(abs(position - (active ?? -1)))
            Text(verbatim: text)
                .font(.system(size: 22 * looks.current.lyricScale, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(looks.current.textAlignment)
                .opacity(position < (active ?? -1) ? 0.3 : 0.4)
                .blur(radius: min(1.6, distance * 0.45))
                .frame(maxWidth: .infinity, alignment: looks.current.frameAlignment)
        }
    }
}

/// The line being sung, redrawn with the display while the song plays: sung words bright, the word being sung
/// brightening as it goes, the rest dim; under it the line's progress.
struct ActiveLyricLine: View {
    let line: LyricLine
    let end: Double
    @ObservedObject var clock: PlaybackClock
    var look: PlayerLook = .standard

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: clock.rate == 0)) { context in
            let now = clock.position(at: context.date)
            VStack(alignment: look.lyricAlignment == .center ? .center : .leading, spacing: 10) {
                words(at: now)
                    .font(.system(size: 28 * look.lyricScale, weight: .heavy))
                    .multilineTextAlignment(look.textAlignment)
                    .frame(maxWidth: .infinity, alignment: look.frameAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                GeometryReader { box in
                    let fraction = end > line.start ? min(1, max(0, (now - line.start) / (end - line.start))) : 0
                    Capsule()
                        .fill(LinearGradient(colors: [Color.devil, Color.orange, Color.yellow], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(4, box.size.width * fraction), height: 3)
                }
                .frame(height: 3)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: line.text))
    }

    private func words(at now: Double) -> Text {
        guard !line.words.isEmpty else { return Text(verbatim: line.text).foregroundColor(.white) }
        return line.words.reduce(Text(verbatim: "")) { text, word in
            text + Text(verbatim: word.text).foregroundColor(.white.opacity(level(word, at: now)))
        }
    }

    private func level(_ word: LyricWord, at now: Double) -> Double {
        let stop = word.end ?? word.start + 0.4
        if now >= stop { return 1 }
        if now <= word.start { return 0.42 }
        return 0.42 + 0.58 * (now - word.start) / max(0.05, stop - word.start)
    }
}

/// The compact layout's lyrics under the title: the line now, bright, and the next two, dim. A tap opens the lyrics.
struct LyricPreview: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var looks = LookStore.shared

    var body: some View {
        VStack(alignment: looks.current.lyricAlignment == .center ? .center : .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { position, text in
                Text(verbatim: text)
                    .font(.system(size: (position == 0 ? 20 : 17) * looks.current.lyricScale, weight: position == 0 ? .heavy : .semibold))
                    .foregroundStyle(.white.opacity(position == 0 ? 1 : 0.45))
                    .lineLimit(2)
                    .multilineTextAlignment(looks.current.textAlignment)
                    .frame(maxWidth: .infinity, alignment: looks.current.frameAlignment)
            }
        }
        .frame(minHeight: 96, alignment: .top)
        .animation(.easeOut(duration: 0.25), value: lines)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.easeInOut(duration: 0.35)) { player.showLyrics = true } }
        .onAppear { player.loadLyrics() }
    }

    private var lines: [String] {
        guard case .loaded(let lyrics) = player.lyrics, !lyrics.lines.isEmpty else { return [] }
        let start = lyrics.lines.lastIndex(where: { $0.start <= clock.elapsed + 0.15 }) ?? 0
        return lyrics.lines[start..<min(lyrics.lines.count, start + 3)].map { $0.text.trimmingCharacters(in: .whitespaces).isEmpty ? "\u{266A}" : $0.text }
    }
}

/// The small live lyric under the title in the full player: "♪ the line now ›", Instrumental between lines,
/// nothing when the song has no lyrics. A tap opens the lyrics.
struct LyricChip: View {
    @ObservedObject var clock: PlaybackClock
    @EnvironmentObject private var player: PlayerModel
    /// The line on show: it follows `text` with a slide, so the lines flow by like running text.
    @State private var shown: String?

    var body: some View {
        Group {
            if let line = shown {
                Button {
                    withAnimation(.easeInOut(duration: 0.35)) { player.showLyrics = true }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "music.note").font(.footnote.weight(.semibold))
                        ZStack(alignment: .leading) {
                            // The old line rises out at the top while the new one rises in from below; a long line
                            // then glides sideways.
                            MarqueeText(text: line, font: .subheadline.weight(.semibold), speed: 40, delay: 0.7)
                                .id(line)
                                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                        removal: .move(edge: .top).combined(with: .opacity)))
                        }
                        .frame(height: 22)
                        .clipped()
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).opacity(0.6)
                    }
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(height: 22)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Lyrics"))
                .accessibilityValue(Text(verbatim: line))
            } else {
                Color.clear.frame(height: 22)
            }
        }
        .onAppear {
            player.loadLyrics()
            shown = text
        }
        .onChange(of: text) { next in
            withAnimation(.spring(response: 0.55, dampingFraction: 0.9)) { shown = next }
        }
    }

    /// The line to show, "Instrumental" in a gap, nil without lyrics.
    private var text: String? {
        guard case .loaded(let lyrics) = player.lyrics else { return nil }
        let instrumental = String(localized: "Instrumental")
        if lyrics.instrumental { return instrumental }
        guard !lyrics.lines.isEmpty else { return lyrics.plain == nil ? nil : String(localized: "Lyrics") }
        let now = clock.elapsed
        guard let position = lyrics.lines.lastIndex(where: { $0.start <= now + 0.15 }) else { return instrumental }
        let line = lyrics.lines[position]
        let next = lyrics.lines.indices.contains(position + 1) ? lyrics.lines[position + 1].start : nil
        // A long pause after a line that has ended: the music alone.
        if let end = line.end, now > end + 1, (next ?? .infinity) - now > 2 { return instrumental }
        let words = line.text.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? instrumental : words
    }
}

/// The lyrics' header: a small cover, the title and artist (gliding when long), the like and the song menu.
/// Dragging it down goes back to the player.
struct LyricsHeader: View {
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: player.current?.artworkUrl ?? "", size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                MarqueeText(text: player.current?.title ?? "", font: .headline)
                MarqueeText(text: player.current?.artistLine ?? "", font: .subheadline)
                    .foregroundStyle(.white.opacity(0.7))
            }
            if let song = player.current {
                if song.isStreamable {
                    Button { library.toggleLike(song) } label: {
                        Image(systemName: library.isLiked(song) ? "heart.fill" : "heart")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(library.isLiked(song) ? Color.devil : Color.white)
                            .frame(width: 40, height: 40)
                            .capsuleGlass()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(library.isLiked(song) ? Text("Remove from Liked") : Text("Like"))
                }
                Menu { SongMenu(item: song) } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.bold))
                        .frame(width: 40, height: 40)
                        .capsuleGlass()
                }
                .accessibilityLabel(Text("More"))
            }
        }
        .padding(.top, 14)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 12).onEnded { drag in
            if drag.translation.height > 50 { withAnimation(.easeInOut(duration: 0.35)) { player.showLyrics = false } }
        })
    }
}

/// A line of the song as a picture to share: the line large on the cover's colours, the song and Devil Music
/// beneath. Drawn with ImageRenderer, shared with the system share sheet.
struct LyricCardSheet: View {
    let line: LyricLine
    let song: MediaItem
    let artwork: UIImage?
    let palette: [UIColor]
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                LyricCard(line: line.text, song: song, artwork: artwork, palette: palette)
                    .frame(width: 300, height: 375)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
                if let rendered {
                    let picture = Image(uiImage: rendered)
                    ShareLink(item: picture, preview: SharePreview(Text(verbatim: song.title), image: picture)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(DevilGlassButtonStyle(prominent: true))
                } else {
                    ProgressView()
                }
            }
            .padding()
            .devilPage()
            .navigationTitle(Text("Lyric Card"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .task { render() }
        }
        .presentationDetents([.large])
    }

    @MainActor
    private func render() {
        let renderer = ImageRenderer(content: LyricCard(line: line.text, song: song, artwork: artwork, palette: palette).frame(width: 1080, height: 1350))
        renderer.scale = 1
        rendered = renderer.uiImage
    }
}

/// The card itself, drawn at any size (the preview and the 1080 × 1350 picture share it).
struct LyricCard: View {
    let line: String
    let song: MediaItem
    let artwork: UIImage?
    let palette: [UIColor]

    var body: some View {
        GeometryReader { box in
            let unit = box.size.width / 300
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Color.black.opacity(0.25)
                VStack(alignment: .leading, spacing: 16 * unit) {
                    HStack(spacing: 10 * unit) {
                        Group {
                            if let artwork {
                                Image(uiImage: artwork).resizable().scaledToFill()
                            } else {
                                Color.white.opacity(0.15)
                            }
                        }
                        .frame(width: 44 * unit, height: 44 * unit)
                        .clipShape(RoundedRectangle(cornerRadius: 8 * unit, style: .continuous))
                        VStack(alignment: .leading, spacing: 2 * unit) {
                            Text(verbatim: song.title).font(.system(size: 15 * unit, weight: .bold)).lineLimit(1)
                            Text(verbatim: song.artistLine).font(.system(size: 13 * unit)).opacity(0.75).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: line)
                        .font(.system(size: 30 * unit, weight: .heavy))
                        .lineLimit(7)
                        .minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    HStack(spacing: 6 * unit) {
                        Image(systemName: "music.note").font(.system(size: 11 * unit, weight: .bold))
                        Text(verbatim: "Devil Music").font(.system(size: 12 * unit, weight: .semibold))
                    }
                    .opacity(0.7)
                }
                .foregroundStyle(.white)
                .padding(24 * unit)
            }
        }
    }

    private var colors: [Color] {
        let base = palette.isEmpty ? [UIColor.darkGray, UIColor.black] : palette
        return base.prefix(3).map { Color(uiColor: $0.playerBackground(darker: false)) }
    }
}
