import SwiftUI

/// An album, playlist, artist, mix or category page, or a shelf's "See All" page, pushed on the tab's stack (the
/// edge swipe back is the system's own).
struct DetailView: View {
    let destination: Destination
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore
    @State private var page: CatalogPage?
    @State private var failure: String?

    private var item: MediaItem? {
        if case .item(let item) = destination { return item }
        return nil
    }

    private var title: String {
        switch destination {
        case .item(let item): return item.title
        case .link(_, let title): return title
        // Only catalog pages open here (DestinationView sends the library's own pages elsewhere).
        default: return ""
        }
    }

    /// An album, artist or catalog playlist page can be added to the library, with the page's cover.
    private var savable: MediaItem? {
        guard let item, [.album, .artist, .playlist].contains(item.kind), item.id.hasPrefix("MPRE") || item.id.hasPrefix("UC") || item.id.hasPrefix("VL") else { return nil }
        return item.withArtwork(page?.artworkUrl)
    }

    private var cover: String? { page?.artworkUrl ?? item.map(\.artworkUrl) }

    /// The page's songs, with the page cover for tracks that have none (album tracks).
    private func songs(of shelf: Shelf) -> [MediaItem] { shelf.items.map { $0.withArtwork(cover) } }

    private var allSongs: [MediaItem] {
        guard let page else { return [] }
        let firstSongShelf = page.shelves.first(where: \.songsOnly) ?? page.shelves.first
        return firstSongShelf.map { songs(of: $0) }?.filter(\.isPlayable) ?? []
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if let page {
                    LazyVStack(alignment: .leading, spacing: 28) {
                        ForEach(Array(page.shelves.enumerated()), id: \.offset) { _, shelf in
                            if shelf.songsOnly {
                                songList(shelf)
                            } else {
                                ShelfSection(shelf: shelf)
                            }
                        }
                    }
                    .padding(.vertical, 20)
                } else {
                    LoadState(failure: failure) { Task { await load() } }
                }
            }
        }
        .miniPlayerInset()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let item = savable {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { library.toggleSaved(item) } label: {
                        Image(systemName: library.isSaved(item) ? "checkmark.circle.fill" : "plus.circle")
                    }
                    .accessibilityLabel(library.isSaved(item) ? Text("Remove from Library") : Text("Add to Library"))
                }
            }
        }
        .task { if page == nil { await load() } }
    }

    private var header: some View {
        VStack(spacing: 10) {
            ArtworkView(url: cover ?? "", size: 230, cornerRadius: 12, circle: item?.kind == .artist)
                .shadow(color: .black.opacity(0.2), radius: 16, y: 8)
                .padding(.top, 12)
            Text(title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let subtitle = item?.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            if !allSongs.isEmpty {
                HStack(spacing: 12) {
                    Button { player.play(allSongs, shuffled: false) } label: {
                        Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
                    }
                    Button { player.play(allSongs, shuffled: true) } label: {
                        Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
                    }
                    DownloadButton(items: allSongs)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .tint(Color.devil)
                .font(.body.weight(.semibold))
                .padding(.top, 6)
            }
        }
        .padding(.horizontal, 20)
    }

    private func songList(_ shelf: Shelf) -> some View {
        let rows = songs(of: shelf)
        let numbered = item?.kind == .album && shelf.title.isEmpty
        return VStack(alignment: .leading, spacing: 4) {
            if !shelf.title.isEmpty {
                Text(shelf.title)
                    .font(.title2.weight(.bold))
                    .padding(.horizontal, 20)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { position, song in
                    Button { player.play(rows, startAt: song) } label: {
                        SongRow(item: song, artworkSize: 48, number: numbered ? position + 1 : nil)
                    }
                    .buttonStyle(.plain)
                    .itemMenu(song)
                    if position < rows.count - 1 { Divider().padding(.leading, numbered ? 40 : 60) }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func load() async {
        failure = nil
        do {
            switch destination {
            case .item(let item): page = try await Core.page(for: item)
            case .link(let link, _): page = try await Core.page(for: link)
            default: break
            }
        } catch {
            failure = Core.message(for: error)
        }
        ScreenshotMode.ready("album")
    }
}
