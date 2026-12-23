import SwiftUI

/// Home: the listener's own tiles (Liked Songs, Downloaded, Recently Played, Your Mixes), then the shelves the
/// core composes as the desktop does: new releases of their artists, Recently played, Listen again, Liked lately,
/// favourites not heard for a while, their artists and saved albums, mixes of their favourite artists, and the
/// catalog (YouTube Music's home, the international charts, today's hits, similar artists, a daily genre chart,
/// live performances, covers). Signed in, YouTube Music's own home replaces the guest catalog.
struct HomeView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @EnvironmentObject private var player: PlayerModel
    @State private var page: HomePage?
    @State private var failure: String?
    @State private var loading = false
    /// The account state the shelves were loaded for; a sign-in or sign-out loads them again.
    @State private var loadedFor: Bool?

    private var shelves: [HomeShelf] { page?.shelves ?? [] }

    private var mixes: [MediaItem] {
        var seen = Set<String>()
        return shelves.flatMap(\.items).filter { $0.kind == .mix && seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack(path: $router.homePath) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 30) {
                        VStack(spacing: 12) {
                            hero
                            tiles
                        }
                        if shelves.isEmpty {
                            LoadState(failure: failure, shelves: true) { Task { await load(force: true) } }
                        } else {
                            LazyVStack(alignment: .leading, spacing: 30) {
                                ForEach(Array(shelves.enumerated()), id: \.offset) { index, shelf in
                                    ShelfSection(shelf: display(shelf))
                                        .id(index)
                                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                                }
                            }
                            .animation(.easeOut(duration: 0.35), value: shelves.count)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .miniPlayerInset()
                .devilPageLit()
                .navigationTitle("Home")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                            .accessibilityLabel(Text("Settings"))
                    }
                }
                .refreshable { await load(force: true) }
                .navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
                .task(id: library.accounts.youtube) {
                    if loadedFor != library.accounts.youtube || page == nil { await load(force: false) }
                    if ScreenshotMode.scene == "homescroll", shelves.count > 2 {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        withAnimation { proxy.scrollTo(min(3, shelves.count - 1), anchor: .top) }
                        ScreenshotMode.readyLater("homescroll", after: 2)
                    }
                }
            }
        }
    }

    /// The shelf with its title in the listener's language (the catalog's own titles stay as served).
    private func display(_ shelf: HomeShelf) -> Shelf {
        Shelf(title: title(of: shelf), strapline: nil, items: shelf.items, more: shelf.more)
    }

    private func title(of shelf: HomeShelf) -> String {
        switch shelf.kind {
        case .newFromArtists: return String(localized: "New from your artists")
        case .recentlyPlayed: return String(localized: "Recently played")
        case .listenAgain: return String(localized: "Listen again")
        case .likedLately: return String(localized: "Liked lately")
        case .forgotten: return String(localized: "You haven't listened in a while")
        case .yourArtists: return String(localized: "Your artists")
        case .savedAlbums: return String(localized: "Saved albums and playlists")
        case .mixesForYou: return String(localized: "Mixes for you")
        case .topHits: return String(localized: "Top hits")
        case .similar: return String(localized: "Similar to: \(shelf.subject ?? "")")
        case .live: return String(localized: "Live performances")
        case .covers: return String(localized: "Covers and remixes")
        case .served, .chart, .genre: return shelf.title
        }
    }

    /// The first thing on the page: the song to go on with, the one that plays or the last one heard.
    @ViewBuilder
    private var hero: some View {
        if let song = leadingSong {
            HomeHero(
                song: song,
                isCurrent: player.current == song,
                isPlaying: player.current == song && (player.isPlaying || player.isStarting),
                toggle: { toggleLeading(song) },
                open: { openLeading(song) }
            )
            .padding(.horizontal, Look.margin)
        }
    }

    private var leadingSong: MediaItem? { player.current ?? library.snapshot.recent.first }

    private func toggleLeading(_ song: MediaItem) {
        if player.current == song {
            player.togglePlay()
        } else {
            player.play(library.snapshot.recent, startAt: song)
        }
    }

    private func openLeading(_ song: MediaItem) {
        if player.current == song {
            player.showFullPlayer = true
        } else {
            player.play(library.snapshot.recent, startAt: song)
        }
    }

    private var tiles: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            tile(.liked, "Liked Songs", "heart.fill", detail: count(library.snapshot.liked.count))
            tile(.downloads, "Downloaded", "arrow.down.circle.fill", detail: count(downloads.saved.count), busy: !downloads.active.isEmpty)
            tile(.recent, "Recently Played", "clock.fill", detail: library.snapshot.recent.first?.title)
            if mixes.isEmpty {
                tile(.playlists, "Playlists", "music.note.list", detail: count(library.snapshot.playlists.count + library.snapshot.synced.count))
            } else {
                tile(.items(title: String(localized: "Your Mixes"), items: mixes), "Your Mixes", "sparkles", detail: count(mixes.count))
            }
            // Pinned playlists join the tiles with their cover collage (desktop home tiles), at most four.
            ForEach(library.snapshot.playlists.filter(\.pinned).prefix(4), id: \.id) { list in
                tile(.playlist(id: list.id), LocalizedStringKey(stringLiteral: ""), "", detail: count(list.items.count), verbatim: list.name, playlist: list)
            }
        }
        .padding(.horizontal, Look.margin)
    }

    private func count(_ value: Int) -> String? { value > 0 ? "\(value)" : nil }

    private func tile(_ destination: Destination, _ title: LocalizedStringKey, _ symbol: String, detail: String?, busy: Bool = false, verbatim: String? = nil, playlist: Playlist? = nil) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 10) {
                if let playlist {
                    PlaylistArtwork(items: playlist.items, name: playlist.name, size: 38, cornerRadius: 7)
                } else {
                    SignPlate(symbol: symbol, tone: symbol == "heart.fill" ? Color.devil : Color.ink)
                }
                VStack(alignment: .leading, spacing: 1) {
                    (verbatim.map { Text(verbatim: $0) } ?? Text(title))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let detail {
                        Text(verbatim: detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if busy { ProgressRing(fraction: nil, lineWidth: 2).frame(width: 14, height: 14) }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(Color.plate, in: RoundedRectangle(cornerRadius: Look.card, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
    }

    private func load(force: Bool) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        failure = nil
        let account = library.accounts.youtube
        // What is kept shows at once; the fresh shelves replace it when they arrive.
        if page == nil || loadedFor != account, let now = Core.homeNow(account: account), !now.shelves.isEmpty {
            page = now
        }
        do {
            let fresh = try await Core.homeFresh(account: account, force: force)
            withAnimation(.easeOut(duration: 0.3)) { page = fresh }
            loadedFor = account
            if fresh.shelves.isEmpty { failure = String(localized: "YouTube Music sent an empty home page. Pull to refresh.") }
        } catch {
            failure = Core.message(for: error)
        }
        ScreenshotMode.ready("home")
    }
}

/// One large place for the song to go on with: its cover, what it is, and the play key.
private struct HomeHero: View {
    let song: MediaItem
    let isCurrent: Bool
    let isPlaying: Bool
    let toggle: () -> Void
    let open: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ArtworkView(url: song.artworkUrl, size: 96, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 3) {
                (isCurrent ? Text("Now Playing") : Text("Recently Played"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(song.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .foregroundStyle(.primary)
                Text(song.artistLine)
                    .font(.subheadline)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(action: toggle) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(Color.page)
                    .frame(width: 52, height: 52)
                    .background(Color.ink, in: Circle())
            }
            .buttonStyle(PressScale())
            .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play"))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.plate, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }
}
