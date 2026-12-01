import SwiftUI

/// The long-press menu of a song: queue, like, playlists, download, artist and album, share.
struct SongMenu: View {
    let item: MediaItem
    /// Set inside one of the listener's playlists: adds "Remove from Playlist".
    var playlistID: String?

    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @EnvironmentObject private var router: Router
    @Environment(\.pickPlaylist) private var pickPlaylist

    var body: some View {
        if item.isPlayable {
            Button { player.playNext(item) } label: { Label("Play Next", systemImage: "text.insert") }
            Button { player.addToQueue(item) } label: { Label("Add to Queue", systemImage: "text.append") }
        }
        if item.canFile {
            Divider()
            if item.isStreamable {
                Button { library.toggleLike(item) } label: {
                    if library.isLiked(item) {
                        Label("Remove from Liked", systemImage: "heart.slash")
                    } else {
                        Label("Like", systemImage: "heart")
                    }
                }
            }
            Button { pickPlaylist([item]) } label: { Label("Add to Playlist\u{2026}", systemImage: "text.badge.plus") }
            if let playlistID {
                Button(role: .destructive) { library.remove(songID: item.id, fromList: playlistID) } label: {
                    Label("Remove from Playlist", systemImage: "minus.circle")
                }
            }
            if item.isStreamable { downloadButton }
        }
        Divider()
        if let artist = item.artists.first {
            Button { go(to: Lookup(kind: .artist, query: artist, title: artist)) } label: { Label("Go to Artist", systemImage: "music.mic") }
        }
        if let album = item.albumName {
            Button { go(to: Lookup(kind: .album, query: "\(item.artists.first ?? "") \(album)", title: album)) } label: { Label("Go to Album", systemImage: "square.stack") }
        }
        if let link = item.shareURL {
            ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        if downloads.isSaved(item.id) {
            Button(role: .destructive) { downloads.delete(item.id) } label: { Label("Remove Download", systemImage: "trash") }
        } else if downloads.progress(of: item.id) != nil {
            Button { downloads.delete(item.id) } label: { Label("Cancel Download", systemImage: "xmark.circle") }
        } else {
            Button { downloads.save(item) } label: { Label("Download", systemImage: "arrow.down.circle") }
        }
    }

    private func go(to lookup: Lookup) {
        player.showFullPlayer = false
        router.open(.lookup(lookup))
    }
}

/// The long-press menu of an album, artist or catalog playlist card.
struct CollectionMenu: View {
    let item: MediaItem
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        if [.album, .artist, .playlist].contains(item.kind) {
            Button { library.toggleSaved(item) } label: {
                if library.isSaved(item) {
                    Label("Remove from Library", systemImage: "minus.circle")
                } else {
                    Label("Add to Library", systemImage: "plus")
                }
            }
        }
        if let link = item.shareURL {
            ShareLink(item: link) { Label("Share", systemImage: "square.and.arrow.up") }
        }
    }
}

extension View {
    /// The song or collection menu on long press, whichever fits the item.
    func itemMenu(_ item: MediaItem, playlistID: String? = nil) -> some View {
        contextMenu {
            if item.kind == .song {
                SongMenu(item: item, playlistID: playlistID)
            } else {
                CollectionMenu(item: item)
            }
        }
    }
}

/// A download's state as a small mark: a ring that fills while downloading, an arrow once saved.
struct DownloadBadge: View {
    let id: String
    var size: CGFloat = 14
    @EnvironmentObject private var downloads: DownloadCenter

    var body: some View {
        if let progress = downloads.progress(of: id) {
            ProgressRing(fraction: progress.phase == .downloading ? progress.fraction : nil, lineWidth: 2)
                .frame(width: size, height: size)
                .accessibilityLabel(Text("Downloading"))
        } else if downloads.isSaved(id) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: size))
                .foregroundStyle(.secondary)
                .accessibilityLabel(Text("Downloaded"))
        }
    }
}

/// A circular progress mark; `fraction` nil spins (waiting in the queue).
struct ProgressRing: View {
    let fraction: Double?
    var lineWidth: CGFloat = 3
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction.map { max(0.03, $0) } ?? 0.25)
                .stroke(Color.devil, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(fraction == nil && spin ? 270 : -90))
                .animation(fraction == nil ? .linear(duration: 1).repeatForever(autoreverses: false) : .easeOut(duration: 0.2), value: spin)
                .animation(.easeOut(duration: 0.2), value: fraction)
        }
        .onAppear { spin = true }
    }
}

/// A download control for a page or the player: Download, a filling ring while it runs (tap to cancel), a
/// checkmark once saved.
struct DownloadButton: View {
    let items: [MediaItem]
    var size: CGFloat = 22
    @EnvironmentObject private var downloads: DownloadCenter

    private var songs: [MediaItem] { items.filter(\.canFile) }
    private var savedCount: Int { songs.filter { downloads.isSaved($0.id) }.count }
    private var running: [DownloadCenter.Progress] { songs.compactMap { downloads.progress(of: $0.id) } }

    var body: some View {
        Button(action: tap) {
            Group {
                if !running.isEmpty {
                    ProgressRing(fraction: ringFraction, lineWidth: 2.5)
                        .frame(width: size - 2, height: size - 2)
                } else if !songs.isEmpty && savedCount == songs.count {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: size))
                } else {
                    Image(systemName: "arrow.down.circle").font(.system(size: size))
                }
            }
            .frame(width: size + 14, height: size + 14)
            .contentShape(Rectangle())
        }
        .disabled(songs.isEmpty)
        .accessibilityLabel(running.isEmpty ? Text("Download") : Text("Cancel Download"))
    }

    /// The whole page's progress for several songs; one song's own (or a spinner while it waits).
    private var ringFraction: Double? {
        if songs.count > 1 {
            let done = Double(savedCount) + running.reduce(0) { $0 + $1.fraction }
            return done / Double(songs.count)
        }
        guard let only = running.first, only.phase == .downloading else { return nil }
        return only.fraction
    }

    private func tap() {
        if !running.isEmpty {
            songs.filter { downloads.progress(of: $0.id) != nil }.forEach { downloads.delete($0.id) }
        } else if savedCount < songs.count {
            downloads.saveAll(songs)
        }
    }
}
