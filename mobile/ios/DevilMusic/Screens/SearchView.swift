import SwiftUI

/// The system search field with YouTube Music's suggestions; results as native list sections. Tapping a song
/// plays it with the songs around it; anything else opens its page.
struct SearchView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var player: PlayerModel
    @State private var filter: SearchFilter = .all
    @State private var ideas: [String] = []
    @State private var page: CatalogPage?
    @State private var failure: String?
    @State private var searching = false
    @State private var recognizing = false

    var body: some View {
        NavigationStack(path: $router.searchPath) {
            List {
                if !router.submittedQuery.isEmpty {
                    Picker("Show", selection: $filter) {
                        Text("All").tag(SearchFilter.all)
                        Text("Songs").tag(SearchFilter.songs)
                        Text("Albums").tag(SearchFilter.albums)
                        Text("Artists").tag(SearchFilter.artists)
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
                results
            }
            .listStyle(.plain)
            .miniPlayerInset()
            .navigationTitle("Search")
            .searchable(text: $router.searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Artists, songs, albums"))
            .searchSuggestions {
                ForEach(ideas, id: \.self) { idea in
                    Button {
                        router.searchText = idea
                        router.submittedQuery = idea
                    } label: {
                        Label(idea, systemImage: "magnifyingglass")
                    }
                    .foregroundStyle(.primary)
                }
            }
            .onSubmit(of: .search) { router.submittedQuery = router.searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
            .onChange(of: router.searchText) { text in
                if text.isEmpty { router.submittedQuery = "" }
            }
            .task(id: router.searchText) { await suggest(router.searchText) }
            .task(id: SearchKey(query: router.submittedQuery, filter: filter)) { await run() }
            .navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if #available(iOS 17.0, *) {
                        Button { recognizing = true } label: { Image(systemName: "waveform.badge.magnifyingglass") }
                            .accessibilityLabel(Text("What's Playing?"))
                    }
                }
            }
            .sheet(isPresented: $recognizing) {
                if #available(iOS 17.0, *) { RecognizeView().environmentObject(router) }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        if router.submittedQuery.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "music.magnifyingglass")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(.secondary)
                Text("Find songs, albums and artists on YouTube Music.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
            .listRowSeparator(.hidden)
        } else if let page, !searching {
            if page.shelves.isEmpty {
                Text("Nothing found for \u{201C}\(router.submittedQuery)\u{201D}.")
                    .foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(Array(page.shelves.enumerated()), id: \.offset) { _, shelf in
                Section {
                    ForEach(Array(shelf.items.enumerated()), id: \.offset) { _, item in
                        row(item, in: shelf)
                    }
                } header: {
                    if !shelf.title.isEmpty {
                        Text(shelf.title).font(.title3.weight(.bold)).foregroundStyle(.primary).textCase(nil)
                    }
                }
            }
        } else {
            LoadState(failure: failure) { Task { await run() } }
                .listRowSeparator(.hidden)
        }
    }

    @ViewBuilder
    private func row(_ item: MediaItem, in shelf: Shelf) -> some View {
        if item.isPlayable {
            Button { player.play(shelf.items, startAt: item) } label: { SongRow(item: item, artworkSize: 48) }
                .buttonStyle(.plain)
                .itemMenu(item)
        } else {
            NavigationLink(value: Destination.item(item)) { PageRow(item: item) }
                .itemMenu(item)
        }
    }

    private func suggest(_ text: String) async {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 2, query != router.submittedQuery else { ideas = []; return }
        // Wait for a pause in typing: one request per pause, not per letter.
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        ideas = (try? await Core.ideas(for: query)) ?? []
    }

    private func run() async {
        let query = router.submittedQuery
        guard !query.isEmpty else { page = nil; return }
        searching = true
        failure = nil
        do {
            let found = try await Core.find(query, filter: filter)
            guard !Task.isCancelled else { return }
            page = found
        } catch {
            guard !Task.isCancelled else { return }
            page = nil
            failure = Core.message(for: error)
        }
        searching = false
        ScreenshotMode.ready("search")
    }
}

private struct SearchKey: Hashable {
    let query: String
    let filter: SearchFilter
}
