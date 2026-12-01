import SwiftUI

/// Home: the listener's own blocks first (Liked Songs, Downloaded, Recently Played, Your Mixes), then YouTube
/// Music's shelves (the listener's own once signed in), as native rows under a large title.
struct HomeView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @State private var shelves: [Shelf] = []
    @State private var failure: String?
    @State private var loading = false
    /// The account state the shelves were loaded for; a sign-in or sign-out loads them again.
    @State private var loadedFor: Bool?

    private var mixes: [MediaItem] {
        var seen = Set<String>()
        return shelves.flatMap(\.items).filter { $0.kind == .mix && seen.insert($0.id).inserted }
    }

    var body: some View {
        NavigationStack(path: $router.homePath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    tiles
                    if shelves.isEmpty {
                        LoadState(failure: failure) { Task { await load() } }
                    } else {
                        LazyVStack(alignment: .leading, spacing: 30) {
                            ForEach(Array(shelves.enumerated()), id: \.offset) { _, shelf in
                                ShelfSection(shelf: shelf)
                            }
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .miniPlayerInset()
            .navigationTitle("Home")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(Text("Settings"))
                }
            }
            .refreshable { await load() }
            .navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
        }
        .task(id: library.accounts.youtube) {
            if loadedFor != library.accounts.youtube || shelves.isEmpty { await load() }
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
        }
        .padding(.horizontal, 20)
    }

    private func count(_ value: Int) -> String? { value > 0 ? "\(value)" : nil }

    private func tile(_ destination: Destination, _ title: LocalizedStringKey, _ symbol: String, detail: String?, busy: Bool = false) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(Color.devil)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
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
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        failure = nil
        let account = library.accounts.youtube
        do {
            let feed = try await Core.home(account: account)
            shelves = feed.shelves
            loadedFor = account
            if shelves.isEmpty { failure = String(localized: "YouTube Music sent an empty home page. Pull to refresh.") }
        } catch {
            failure = Core.message(for: error)
        }
        ScreenshotMode.ready("home")
    }
}
