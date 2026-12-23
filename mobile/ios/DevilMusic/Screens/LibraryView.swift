import SwiftUI

/// The Library tab: Liked Songs, Playlists, Albums, Artists, Downloaded and Recently Played, as Apple Music lays
/// out its library, with the recent songs underneath.
struct LibraryView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter

    private var snapshot: LibrarySnapshot { library.snapshot }

    var body: some View {
        NavigationStack(path: $router.libraryPath) {
            List {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    Section {
                        row(.liked, "Liked Songs", "heart.fill", snapshot.liked.count)
                        row(.playlists, "Playlists", "music.note.list", snapshot.playlists.count + snapshot.synced.count)
                        row(.collections(.album), "Albums", "square.stack.fill", snapshot.collections.filter { $0.kind == .album }.count)
                        row(.collections(.artist), "Artists", "music.mic", snapshot.collections.filter { $0.kind == .artist }.count)
                        row(.downloads, "Downloaded", "arrow.down.circle.fill", downloads.saved.count, active: !downloads.active.isEmpty)
                        row(.recent, "Recently Played", "clock.fill", snapshot.recent.count)
                        row(.local, "On This iPhone", "internaldrive.fill", LocalLibrary.shared.songs.count)
                        row(.stats, "Your Stats", "chart.bar.fill", 0)
                    }
                    if !snapshot.recent.isEmpty {
                        Section {
                            CardRow(items: Array(snapshot.recent.prefix(20)))
                                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        } header: {
                            Text("Recently Played")
                        }
                    }
                }
                .listRowBackground(Color.plate)
            }
            .listStyle(.insetGrouped)
            .miniPlayerInset()
            .devilPageLit()
            .navigationTitle("Library")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(Text("Settings"))
                }
            }
            .navigationDestination(for: Destination.self) { DestinationView(destination: $0) }
        }
    }

    private func row(_ destination: Destination, _ title: LocalizedStringKey, _ symbol: String, _ count: Int, active: Bool = false) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 14) {
                SignPlate(symbol: symbol, side: 34, tone: symbol == "heart.fill" ? Color.devil : Color.ink)
                Text(title).font(.body)
                Spacer()
                if active {
                    ProgressRing(fraction: nil, lineWidth: 2).frame(width: 16, height: 16)
                }
                if count > 0 {
                    Text(verbatim: "\(count)").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

/// Every page a tab can push.
struct DestinationView: View {
    let destination: Destination
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        switch destination {
        case .item, .link:
            DetailView(destination: destination)
        case .liked:
            SongListPage(title: String(localized: "Liked Songs"), songs: library.snapshot.liked, symbol: "heart.fill", unlike: true,
                         empty: "Songs you like appear here. Tap the heart in the player or long-press a song.")
        case .recent:
            SongListPage(title: String(localized: "Recently Played"), songs: library.snapshot.recent, symbol: "clock.fill",
                         empty: "Songs you play appear here.", onClear: { library.clearRecent() })
        case .downloads:
            DownloadsView()
        case .playlists:
            PlaylistsView()
        case .playlist(let id):
            PlaylistView(id: id)
        case .synced(let id):
            if let list = library.syncedList(id) {
                SongListPage(title: list.name, songs: list.items, symbol: list.source == "spotify" ? "dot.radiowaves.left.and.right" : "play.rectangle.fill",
                             empty: "This list is empty.")
            } else {
                MissingPage()
            }
        case .collections(let kind):
            CollectionsView(kind: kind)
        case .lookup(let lookup):
            LookupView(lookup: lookup)
        case .items(let title, let items):
            ItemsGridView(title: title, items: items)
        case .stats:
            StatsView()
        case .local:
            LocalFilesView()
        }
    }
}

private struct MissingPage: View {
    var body: some View {
        Text("This list no longer exists.")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The top of a list page: its cover or symbol, name, count, and Play, Shuffle and Download.
struct PageHeader: View {
    let title: String
    let songs: [MediaItem]
    var artwork: String?
    var symbol: String?
    /// The listener's own playlist: the desktop's collage of its songs' covers.
    var collage = false

    @EnvironmentObject private var player: PlayerModel

    private var playable: [MediaItem] { songs.filter(\.isPlayable) }

    var body: some View {
        VStack(spacing: 10) {
            if collage {
                PlaylistArtwork(items: songs, name: title, size: 180, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
            } else if let symbol {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color.devil, Color.devil.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 180, height: 180)
                    .overlay(Image(systemName: symbol).font(.system(size: 64, weight: .medium)).foregroundStyle(.white))
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
            } else {
                ArtworkView(url: artwork ?? "", size: 180, cornerRadius: 14)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
            }
            Text(title)
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            Text("Songs: \(songs.count)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !playable.isEmpty {
                PlayShuffleRow(songs: songs)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// Play and Shuffle as glass capsules sized to their words (never broken across lines in any language), with the
/// page's download control.
struct PlayShuffleRow: View {
    let songs: [MediaItem]
    @EnvironmentObject private var player: PlayerModel

    private var playable: [MediaItem] { songs.filter(\.isPlayable) }

    var body: some View {
        // On a narrow screen in a long language, Shuffle shows its icon alone rather than breaking its word.
        ViewThatFits(in: .horizontal) {
            row(shuffleLabel: true)
            row(shuffleLabel: false)
        }
    }

    private func row(shuffleLabel: Bool) -> some View {
        HStack(spacing: 12) {
            Button { player.play(playable, shuffled: false) } label: {
                Label("Play", systemImage: "play.fill").fixedSize()
            }
            .buttonStyle(DevilGlassButtonStyle(prominent: true))
            Button { player.play(playable, shuffled: true) } label: {
                if shuffleLabel {
                    Label("Shuffle", systemImage: "shuffle").fixedSize()
                } else {
                    Image(systemName: "shuffle").accessibilityLabel(Text("Shuffle"))
                }
            }
            .buttonStyle(DevilGlassButtonStyle())
            DownloadButton(items: songs)
                .foregroundStyle(Color.ink)
                .capsuleGlass()
        }
        .fixedSize()
    }
}

/// A list of songs: Liked Songs, Recently Played, a synced account list.
struct SongListPage: View {
    let title: String
    let songs: [MediaItem]
    var symbol: String?
    /// Swipe removes the song from Liked Songs.
    var unlike = false
    let empty: LocalizedStringKey
    var onClear: (() -> Void)?

    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        List {
            PageHeader(title: title, songs: songs, artwork: songs.first?.artworkUrl, symbol: symbol)
                .listRowSeparator(.hidden)
            if songs.isEmpty {
                Text(empty)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
            ForEach(Array(songs.enumerated()), id: \.offset) { _, song in
                Button { player.play(songs, startAt: song) } label: { SongRow(item: song, liked: library.isLiked(song)) }
                    .buttonStyle(.plain)
                    .itemMenu(song)
                    .swipeActions(edge: .leading) {
                        Button { player.playNext(song) } label: { Label("Play Next", systemImage: "text.insert") }
                            .tint(.indigo)
                    }
                    .swipeActions(edge: .trailing) {
                        if unlike {
                            Button(role: .destructive) { library.toggleLike(song) } label: { Label("Remove", systemImage: "heart.slash") }
                        }
                    }
            }
        }
        .listStyle(.plain)
        .miniPlayerInset()
        .devilPage()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let onClear, !songs.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Clear", action: onClear)
                }
            }
        }
    }
}

/// One of the listener's playlists: play, reorder (Edit), swipe to remove, rename, delete.
struct PlaylistView: View {
    let id: String
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    var body: some View {
        if let list = library.playlist(id) {
            List {
                PageHeader(title: list.name, songs: list.items, collage: true)
                    .listRowSeparator(.hidden)
                    .moveDisabled(true)
                    .deleteDisabled(true)
                if list.items.isEmpty {
                    Text("Add songs from their menu: long-press a song and choose Add to Playlist.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
                ForEach(list.items, id: \.id) { song in
                    Button { player.play(list.items, startAt: song) } label: { SongRow(item: song, liked: library.isLiked(song)) }
                        .buttonStyle(.plain)
                        .itemMenu(song, playlistID: id)
                }
                .onMove { library.move(inList: id, from: $0, to: $1) }
                .onDelete { offsets in
                    let ids = offsets.map { list.items[$0].id }
                    ids.forEach { library.remove(songID: $0, fromList: id) }
                }
            }
            .listStyle(.plain)
            .miniPlayerInset()
            .devilPage()
            .navigationTitle(list.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !list.items.isEmpty { EditButton() }
                    Menu {
                        Button { newName = list.name; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete Playlist", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .alert("Rename Playlist", isPresented: $renaming) {
                TextField("Name", text: $newName)
                Button("Save") { library.renameList(id, to: newName) }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Delete this playlist?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete Playlist", role: .destructive) {
                    library.deleteList(id)
                    dismiss()
                }
            }
        } else {
            MissingPage()
        }
    }
}

/// The listener's playlists, and the lists read from their accounts.
struct PlaylistsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @State private var creating = false
    @State private var name = ""
    /// The playlist being filed in a folder, and the folder name typed for it.
    @State private var filing: Playlist?
    @State private var folderText = ""
    /// The folder being renamed.
    @State private var renamingFolder: String?
    @State private var collapsed: Set<String> = []

    var body: some View {
        let groups = library.playlistGroups
        List {
            // The rows of a grouped list are our plates, not the system's grey.
            Group {
                Button { name = ""; creating = true } label: {
                    Label("New Playlist", systemImage: "plus").foregroundStyle(Color.ink)
                }
                pinnedTiles
                Section {
                    ForEach(groups.loose, id: \.id) { list in playlistLink(list) }
                        .onMove { move(in: groups.loose, from: $0, to: $1, groups: groups) }
                        .onDelete { offsets in offsets.map { groups.loose[$0].id }.forEach { library.deleteList($0) } }
                }
                ForEach(groups.folders) { folder in
                    Section {
                        if !collapsed.contains(folder.name.lowercased()) {
                            ForEach(folder.lists, id: \.id) { list in playlistLink(list) }
                                .onMove { move(in: folder.lists, from: $0, to: $1, groups: groups) }
                                .onDelete { offsets in offsets.map { folder.lists[$0].id }.forEach { library.deleteList($0) } }
                        }
                    } header: {
                        HStack {
                            Button {
                                let key = folder.name.lowercased()
                                withAnimation { if collapsed.contains(key) { collapsed.remove(key) } else { collapsed.insert(key) } }
                            } label: {
                                Label {
                                    Text(verbatim: folder.name)
                                } icon: {
                                    Image(systemName: collapsed.contains(folder.name.lowercased()) ? "folder" : "folder.fill")
                                }
                            }
                            Spacer()
                            Menu {
                                Button { folderText = folder.name; renamingFolder = folder.name } label: { Label("Rename Folder", systemImage: "pencil") }
                                Button(role: .destructive) { library.renameFolder(folder.name, to: "") } label: { Label("Remove Folder", systemImage: "folder.badge.minus") }
                            } label: { Image(systemName: "ellipsis.circle") }
                            .accessibilityLabel(Text("More"))
                        }
                        .textCase(nil)
                    }
                }
                synced("youtube", title: "From YouTube Music")
                synced("spotify", title: "From Spotify")
            }
            .listRowBackground(Color.plate)
        }
        .listStyle(.insetGrouped)
        .miniPlayerInset()
        .devilPage()
        .navigationTitle("Playlists")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { EditButton() } }
        .alert("New Playlist", isPresented: $creating) {
            TextField("Name", text: $name)
            Button("Create") {
                if let id = library.makePlaylist(named: name, with: []) { router.open(.playlist(id: id)) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Move to Folder", isPresented: Binding(get: { filing != nil }, set: { if !$0 { filing = nil } })) {
            TextField("Folder", text: $folderText)
            Button("Move") { if let list = filing { library.file(list.id, inFolder: folderText) } }
            if filing?.folder != nil {
                Button("Remove from Folder", role: .destructive) { if let list = filing { library.file(list.id, inFolder: nil) } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("A playlist goes into the folder with this name; a new name makes a new folder.")
        }
        .alert("Rename Folder", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
            TextField("Folder", text: $folderText)
            Button("Rename") { if let old = renamingFolder { library.renameFolder(old, to: folderText) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func playlistLink(_ list: Playlist) -> some View {
        NavigationLink(value: Destination.playlist(id: list.id)) {
            listRow(name: list.name, items: list.items)
        }
        .contextMenu {
            Button { library.setPinned(list.id, !list.pinned) } label: {
                list.pinned ? Label("Unpin", systemImage: "pin.slash") : Label("Pin", systemImage: "pin")
            }
            Button { folderText = list.folder ?? ""; filing = list } label: { Label("Move to Folder", systemImage: "folder") }
        }
        .swipeActions(edge: .leading) {
            Button { library.setPinned(list.id, !list.pinned) } label: {
                list.pinned ? Label("Unpin", systemImage: "pin.slash") : Label("Pin", systemImage: "pin")
            }
            .tint(Color.devil)
        }
    }

    /// A drag inside one group: the whole library order is saved, the other groups as they are.
    private func move(in lists: [Playlist], from source: IndexSet, to destination: Int, groups: PlaylistGroups) {
        var moved = lists.map(\.id)
        moved.move(fromOffsets: source, toOffset: destination)
        let groupIDs = Set(moved)
        var order: [String] = []
        var placed = false
        for id in groups.loose.map(\.id) + groups.folders.flatMap({ $0.lists.map(\.id) }) {
            if groupIDs.contains(id) {
                if !placed { order.append(contentsOf: moved); placed = true }
            } else {
                order.append(id)
            }
        }
        library.reorderLists(order)
    }

    @ViewBuilder
    private func synced(_ source: String, title: LocalizedStringKey) -> some View {
        let lists = library.snapshot.synced.filter { $0.source == source }
        if !lists.isEmpty {
            Section {
                ForEach(lists, id: \.id) { list in
                    NavigationLink(value: Destination.synced(id: list.id)) {
                        listRow(name: list.name, items: list.items)
                    }
                }
            } header: {
                Text(title)
            }
        }
    }

    private func listRow(name: String, items: [MediaItem]) -> some View {
        HStack(spacing: 12) {
            PlaylistArtwork(items: items, name: name, size: 52, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).lineLimit(1)
                Text("Songs: \(items.count)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    /// Pinned playlists as the desktop shows them: large tiles with the cover collage, at the top.
    @ViewBuilder
    private var pinnedTiles: some View {
        let pinned = library.snapshot.playlists.filter(\.pinned)
        if !pinned.isEmpty {
            Section {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                    ForEach(pinned, id: \.id) { list in
                        NavigationLink(value: Destination.playlist(id: list.id)) {
                            VStack(alignment: .leading, spacing: 6) {
                                GeometryReader { box in
                                    PlaylistArtwork(items: list.items, name: list.name, size: box.size.width, cornerRadius: 12)
                                }
                                .aspectRatio(1, contentMode: .fit)
                                Text(list.name).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                                Text("Songs: \(list.items.count)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(PressScale())
                        .contextMenu {
                            Button { library.setPinned(list.id, false) } label: { Label("Unpin", systemImage: "pin.slash") }
                        }
                    }
                }
                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
            } header: {
                Text("Pinned")
            }
        }
    }
}

/// Saved albums or artists as a grid of covers.
struct CollectionsView: View {
    let kind: ItemKind
    @EnvironmentObject private var library: LibraryStore

    private var items: [MediaItem] { library.snapshot.collections.filter { $0.kind == kind } }

    var body: some View {
        ScrollView {
            if items.isEmpty {
                (kind == .artist ? Text("Artists you add from their page appear here.") : Text("Albums you add from their page appear here."))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(40)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(items, id: \.id) { item in
                    NavigationLink(value: Destination.item(item)) { MediaCard(item: item, side: 160) }
                        .buttonStyle(.plain)
                        .itemMenu(item)
                }
            }
            .padding(20)
        }
        .miniPlayerInset()
        .devilPage()
        .navigationTitle(kind == .artist ? Text("Artists") : Text("Albums"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Songs saved on the iPhone: what is downloading now, with its progress, and what is saved.
struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadCenter
    @EnvironmentObject private var player: PlayerModel

    private var songs: [MediaItem] { downloads.saved.map(\.item) }
    private struct Running: Identifiable {
        let id: String
        let progress: DownloadCenter.Progress
    }

    private var running: [Running] {
        downloads.active.map { Running(id: $0.key, progress: $0.value) }.sorted { $0.id < $1.id }
    }

    var body: some View {
        List {
            // The rows of a grouped list are our plates, not the system's grey.
            Group {
                if !running.isEmpty {
                    Section {
                        ForEach(running) { entry in
                            ActiveDownloadRow(id: entry.id, progress: entry.progress)
                        }
                    } header: {
                        Text("Downloading")
                    }
                }
                Section {
                    if songs.isEmpty && running.isEmpty {
                        Text("Download songs to listen without the internet: tap the arrow on a page or in the player, or long-press a song.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(songs, id: \.id) { song in
                        Button { player.play(songs, startAt: song) } label: { SongRow(item: song) }
                            .buttonStyle(.plain)
                            .itemMenu(song)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) { downloads.delete(song.id) } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                } header: {
                    if !songs.isEmpty { Text("Saved: \(songs.count) · \(byteCount(downloads.totalBytes))") }
                }
            }
            .listRowBackground(Color.plate)
        }
        .listStyle(.insetGrouped)
        .miniPlayerInset()
        .devilPage()
        .navigationTitle("Downloaded")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !songs.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { player.play(songs, shuffled: true) } label: { Image(systemName: "shuffle") }
                        .accessibilityLabel(Text("Shuffle"))
                }
            }
        }
        .task { await downloads.refresh(Array(downloads.active.keys)) }
    }
}

private struct ActiveDownloadRow: View {
    let id: String
    let progress: DownloadCenter.Progress
    @EnvironmentObject private var downloads: DownloadCenter

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: downloads.item(for: id)?.artworkUrl ?? "", size: 44, cornerRadius: 6)
            VStack(alignment: .leading, spacing: 4) {
                Text(downloads.item(for: id)?.title ?? id).lineLimit(1)
                if progress.phase == .downloading {
                    ProgressView(value: progress.fraction).tint(Color.devil)
                    Text(verbatim: "\(Int((progress.fraction * 100).rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("Waiting").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button { downloads.delete(id) } label: {
                Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Cancel Download"))
        }
        .padding(.vertical, 4)
    }
}

/// An artist or album found by name (from a song's menu), then shown as its page.
struct LookupView: View {
    let lookup: Lookup
    @State private var found: MediaItem?
    @State private var failure: String?

    var body: some View {
        if let found {
            DetailView(destination: .item(found))
        } else {
            ScrollView {
                LoadState(failure: failure) { Task { await resolve() } }
            }
            .devilPage()
            .navigationTitle(lookup.title)
            .navigationBarTitleDisplayMode(.inline)
            .task { await resolve() }
        }
    }

    private func resolve() async {
        failure = nil
        do {
            let page = try await Core.find(lookup.query, filter: lookup.kind == .artist ? .artists : .albums)
            let candidates = page.shelves.flatMap(\.items).filter { $0.kind == lookup.kind }
            let exact = candidates.first { $0.title.caseInsensitiveCompare(lookup.title) == .orderedSame }
            if let match = exact ?? candidates.first { found = match } else { failure = String(localized: "Nothing found") }
        } catch {
            failure = Core.message(for: error)
        }
    }
}

/// A grid of cards: the home's mixes.
struct ItemsGridView: View {
    let title: String
    let items: [MediaItem]
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 16)], spacing: 20) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    if item.isPlayable {
                        Button { player.play(items, startAt: item) } label: { MediaCard(item: item, side: 160) }
                            .buttonStyle(.plain)
                            .itemMenu(item)
                    } else {
                        NavigationLink(value: Destination.item(item)) { MediaCard(item: item, side: 160) }
                            .buttonStyle(.plain)
                            .itemMenu(item)
                    }
                }
            }
            .padding(20)
        }
        .miniPlayerInset()
        .devilPage()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Picks a playlist for songs, or makes a new one with them.
struct AddToPlaylistSheet: View {
    let items: [MediaItem]
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var creating = false
    @State private var name = ""

    var body: some View {
        NavigationStack {
            List {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    Button { name = ""; creating = true } label: {
                        Label("New Playlist", systemImage: "plus").foregroundStyle(Color.ink)
                    }
                    ForEach(library.snapshot.playlists, id: \.id) { list in
                        Button {
                            library.add(items, toList: list.id)
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                PlaylistArtwork(items: list.items, name: list.name, size: 44, cornerRadius: 6)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(list.name).foregroundStyle(.primary).lineLimit(1)
                                    Text("Songs: \(list.items.count)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(Color.plate)
            }
            .devilPage()
            .navigationTitle("Add to Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("New Playlist", isPresented: $creating) {
                TextField("Name", text: $name)
                Button("Create") {
                    library.makePlaylist(named: name, with: items)
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }
}
