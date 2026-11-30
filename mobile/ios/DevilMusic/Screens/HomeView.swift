import SwiftUI

/// YouTube Music's home shelves, as native rows under a large title.
struct HomeView: View {
    @EnvironmentObject private var router: Router
    @State private var shelves: [Shelf] = []
    @State private var failure: String?
    @State private var loading = false

    var body: some View {
        NavigationStack(path: $router.homePath) {
            ScrollView {
                if shelves.isEmpty {
                    LoadState(failure: failure) { Task { await load() } }
                } else {
                    LazyVStack(alignment: .leading, spacing: 30) {
                        ForEach(Array(shelves.enumerated()), id: \.offset) { _, shelf in
                            ShelfSection(shelf: shelf)
                        }
                    }
                    .padding(.vertical, 12)
                }
            }
            .miniPlayerInset()
            .navigationTitle("Home")
            .refreshable { await load() }
            .navigationDestination(for: Destination.self) { DetailView(destination: $0) }
        }
        .task { if shelves.isEmpty { await load() } }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        failure = nil
        do {
            let feed = try await Core.home()
            shelves = feed.shelves
            if shelves.isEmpty { failure = String(localized: "YouTube Music sent an empty home page. Pull to refresh.") }
        } catch {
            failure = Core.message(for: error)
        }
        ScreenshotMode.ready("home")
    }
}
