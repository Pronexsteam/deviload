import SwiftUI

/// One home or artist shelf: a title, then songs as a paged grid of rows or other cards as a horizontal row.
struct ShelfSection: View {
    let shelf: Shelf

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if shelf.songsOnly && shelf.items.count > 4 {
                SongGrid(items: shelf.items)
            } else {
                CardRow(items: shelf.items)
            }
        }
    }

    @ViewBuilder
    private var header: some View {
        if !shelf.title.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    if let strapline = shelf.strapline {
                        Text(strapline.uppercased())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    Text(shelf.title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let more = shelf.more {
                    NavigationLink(value: Destination.link(more, title: shelf.title)) {
                        Text("See All").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.horizontal, Look.margin)
        }
    }
}

/// Cards in a horizontal row: albums, playlists, mixes, artists (round) and single songs.
struct CardRow: View {
    let items: [MediaItem]
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(items.enumerated()), id: \.offset) { position, item in
                    if item.isPlayable {
                        Button { player.play(items, startAt: item) } label: { MediaCard(item: item).onAppear { prefetch(after: position) } }
                            .buttonStyle(.plain)
                            .itemMenu(item)
                    } else {
                        NavigationLink(value: Destination.item(item)) { MediaCard(item: item).onAppear { prefetch(after: position) } }
                            .buttonStyle(.plain)
                            .itemMenu(item)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    /// The next few covers load before they scroll into view.
    private func prefetch(after position: Int) {
        let scale = UIScreen.main.scale
        for item in items.dropFirst(position + 1).prefix(3) {
            ImagePipeline.shared.prefetch(Core.artCandidates(item.artworkUrl, points: 150, scale: scale), maxPixels: 150 * scale)
        }
    }
}

struct MediaCard: View {
    let item: MediaItem
    var side: CGFloat = 150

    var body: some View {
        VStack(alignment: item.kind == .artist ? .center : .leading, spacing: 6) {
            ArtworkView(url: item.artworkUrl, size: side, cornerRadius: 10, circle: item.kind == .artist)
            Text(item.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .foregroundStyle(.primary)
            if !item.subtitle.isEmpty {
                Text(item.subtitle)
                    .font(.caption)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: side, alignment: item.kind == .artist ? .center : .leading)
        .contentShape(Rectangle())
    }
}

/// Songs four to a column, scrolling sideways one column at a time (as Apple Music's "Top Picks").
struct SongGrid: View {
    let items: [MediaItem]
    @EnvironmentObject private var player: PlayerModel

    private var columns: [[MediaItem]] {
        stride(from: 0, to: items.count, by: 4).map { Array(items[$0..<min($0 + 4, items.count)]) }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 16) {
                ForEach(Array(columns.enumerated()), id: \.offset) { _, column in
                    VStack(spacing: 0) {
                        ForEach(Array(column.enumerated()), id: \.offset) { position, item in
                            Button { player.play(items, startAt: item) } label: {
                                SongRow(item: item, artworkSize: 48)
                            }
                            .buttonStyle(.plain)
                            .itemMenu(item)
                            if position < column.count - 1 { Divider().padding(.leading, 60) }
                        }
                    }
                    .frame(width: 310)
                }
            }
            .padding(.horizontal, 20)
        }
    }
}

/// A song as a list row: cover (or track number), title, artists, and length or the playing mark.
struct SongRow: View {
    let item: MediaItem
    var artworkSize: CGFloat = 48
    var number: Int?
    /// Whether the song is liked, where the page has the library at hand: then the row keeps a column for the heart.
    /// Given as a value, so the row itself needs no library and can stand in any sheet.
    var liked: Bool?
    @EnvironmentObject private var player: PlayerModel

    private var isCurrent: Bool { player.current == item }

    var body: some View {
        HStack(spacing: 12) {
            if let number {
                Text(verbatim: "\(number)")
                    .font(.body.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
            } else {
                ArtworkView(url: item.artworkUrl, size: artworkSize, cornerRadius: 6)
            }
            VStack(alignment: .leading, spacing: 2) {
                // The song that plays is told by its weight and by the red sign at the end, not by red words.
                Text(item.title)
                    .font(isCurrent ? .body.weight(.semibold) : .body)
                    .lineLimit(1)
                    .foregroundStyle(.primary)
                Text(item.artistLine)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            // Each sign keeps a column of its own: a downloaded song does not push the heart or the time aside.
            if let liked {
                Image(systemName: "heart.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.devil)
                    .opacity(liked ? 1 : 0)
                    .frame(width: 18)
                    .accessibilityHidden(!liked)
            }
            DownloadBadge(id: item.id, size: 13)
                .frame(width: 18)
            Group {
                if isCurrent {
                    Image(systemName: player.isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                        .font(.footnote)
                        .foregroundStyle(Color.devil)
                } else if let seconds = item.durationSeconds {
                    Text(timeText(Double(seconds)))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 40, alignment: .trailing)
        }
        .padding(.vertical, 6)
        .opacity(item.isPlayable ? 1 : 0.45)
        .contentShape(Rectangle())
    }
}

/// A row for search results and lists that are not songs: album, artist, playlist, mix or category.
struct PageRow: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: item.artworkUrl, size: 56, cornerRadius: 6, circle: item.kind == .artist)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body).lineLimit(1)
                Text(item.subtitle.isEmpty ? kindName : item.subtitle)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }

    private var kindName: String {
        switch item.kind {
        case .album: return String(localized: "Album")
        case .artist: return String(localized: "Artist")
        case .playlist: return String(localized: "Playlist")
        case .mix: return String(localized: "Mix")
        case .category: return String(localized: "Genre")
        case .song: return String(localized: "Song")
        case .unknown: return ""
        }
    }
}

/// What is coming in its own shape while it loads, or a failure with a way to try again.
struct LoadState: View {
    let failure: String?
    /// The page is made of shelves of cards (home); otherwise of rows.
    var shelves = false
    let retry: () -> Void

    var body: some View {
        if let failure {
            VStack(spacing: 14) {
                SignPlate(symbol: "wifi.exclamationmark", side: 64)
                Text(failure)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Try Again", action: retry)
                    .buttonStyle(DevilKey(main: true))
            }
            .padding(32)
            .frame(maxWidth: .infinity, minHeight: 320)
        } else {
            Placeholder(shelves: shelves)
        }
    }
}

/// The shape of what is coming, still and quiet: plates where the covers and the lines will stand.
struct Placeholder: View {
    var shelves = false

    var body: some View {
        VStack(alignment: .leading, spacing: shelves ? 30 : 14) {
            if shelves {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 12) {
                        bar(width: 180, height: 18)
                        // Three squares that share the width there is.
                        HStack(spacing: 14) {
                            ForEach(0..<3, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.plate).aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
            } else {
                ForEach(0..<6, id: \.self) { index in
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.plate).frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 8) {
                            bar(width: index % 2 == 0 ? 190 : 150, height: 12)
                            bar(width: 110, height: 10)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.horizontal, Look.margin)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityHidden(true)
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        Capsule().fill(Color.plate).frame(width: width, height: height)
    }
}
