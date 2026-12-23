import SwiftUI

/// Where a card or a library row leads inside a tab's navigation stack.
enum Destination: Hashable {
    case item(MediaItem)
    case link(BrowseLink, title: String)
    case liked
    case downloads
    case recent
    case playlists
    case playlist(id: String)
    case synced(id: String)
    case collections(ItemKind)
    /// An artist or album known only by name: found with one search when opened.
    case lookup(Lookup)
    /// A plain grid of cards (the home's mixes).
    case items(title: String, items: [MediaItem])
    /// Listening statistics and Wrapped.
    case stats
    /// The listener's own music files (On this iPhone).
    case local
}

struct Lookup: Hashable {
    let kind: ItemKind
    let query: String
    let title: String
}

enum AppTab: Hashable { case home, search, library, downloads }

/// Songs waiting for the "Add to Playlist" sheet.
struct SongBatch: Identifiable {
    let id = UUID()
    let items: [MediaItem]
}

extension AccountService: Identifiable {
    public var id: Self { self }

    var displayName: String {
        switch self {
        case .youTube: return "YouTube Music"
        case .spotify: return "Spotify"
        }
    }
}

/// The tabs' navigation paths, the search text and the app-wide sheets, kept outside the views so menus and the
/// screenshot mode can drive them.
@MainActor
final class Router: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var homePath = NavigationPath()
    @Published var searchPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var searchText = ""
    /// The query the results show; set when the listener submits a search.
    @Published var submittedQuery = ""
    @Published var showSettings = false
    @Published var signIn: AccountService?
    @Published var addToPlaylist: SongBatch?
    /// A sync code opened with the Camera app (devilmusic://sync?...).
    @Published var syncLink: SyncLink?

    /// Pushes a page on the current tab.
    func open(_ destination: Destination) {
        switch tab {
        case .home: homePath.append(destination)
        case .search: searchPath.append(destination)
        case .library, .downloads:
            tab = .library
            libraryPath.append(destination)
        }
    }
}

/// Opens the "Add to Playlist" sheet from wherever a song menu is (the root, or the full player's own sheet).
private struct PlaylistPickerKey: EnvironmentKey {
    static let defaultValue: ([MediaItem]) -> Void = { _ in }
}

extension EnvironmentValues {
    var pickPlaylist: ([MediaItem]) -> Void {
        get { self[PlaylistPickerKey.self] }
        set { self[PlaylistPickerKey.self] = newValue }
    }
}

extension MediaItem {
    /// A Spotify song from a synced list: found on YouTube Music when it is played.
    var needsMatch: Bool { id.hasPrefix("spotify:") }

    /// A YouTube song the core can stream or save.
    var isStreamable: Bool { kind == .song && id.count == 11 }

    /// A file of the listener's own on this iPhone (On this iPhone): "local:" and the SHA-256 of the file.
    var isLocal: Bool { kind == .song && id.hasPrefix("local:") }

    /// Songs only: YouTube ones, Spotify ones that are matched when played, and the listener's own files (played
    /// when the file is on this iPhone).
    var isPlayable: Bool { kind == .song && (id.count == 11 || needsMatch || isLocal) }

    /// Songs that can go in a playlist: YouTube songs and the listener's own files.
    var canFile: Bool { isStreamable || isLocal }

    /// The artist line for rows and the player: the linked artists, else the subtitle's first part.
    var artistLine: String {
        if !artists.isEmpty { return artists.joined(separator: ", ") }
        let first = subtitle.components(separatedBy: " · ").first ?? subtitle
        return first.components(separatedBy: " \u{2022} ").first ?? first
    }

    /// The album named in a search result's subtitle ("Artists • Album • 3:05 · plays").
    var albumName: String? {
        let parts = (subtitle.components(separatedBy: " · ").first ?? "").components(separatedBy: " \u{2022} ")
        guard kind == .song, parts.count == 3, parts[2].contains(":"), !parts[1].isEmpty, parts[1] != title else { return nil }
        return parts[1]
    }

    /// The music.youtube.com address of the item, for sharing.
    var shareURL: URL? {
        switch kind {
        case .song where id.count == 11: return URL(string: "https://music.youtube.com/watch?v=\(id)")
        case .album, .artist: return URL(string: kind == .artist ? "https://music.youtube.com/channel/\(id)" : "https://music.youtube.com/browse/\(id)")
        case .playlist where id.hasPrefix("VL"): return URL(string: "https://music.youtube.com/playlist?list=\(id.dropFirst(2))")
        case .mix: return URL(string: "https://music.youtube.com/playlist?list=\(id)")
        default: return nil
        }
    }

    /// The same item with a cover, for album tracks that come without their own.
    func withArtwork(_ url: String?) -> MediaItem {
        guard artworkUrl.isEmpty, let url, !url.isEmpty else { return self }
        return MediaItem(id: id, kind: kind, title: title, subtitle: subtitle, artists: artists, artworkUrl: url,
                         durationSeconds: durationSeconds, videoId: videoId)
    }
}

extension Shelf {
    var songsOnly: Bool { !items.isEmpty && items.allSatisfy { $0.kind == .song } }
}

extension Color {
    /// The app's red (#f3314a), only for what is alive: progress, a like, the bars of a playing song.
    static let devil = Color(red: 0.953, green: 0.192, blue: 0.290)
}

/// "3:05" for a song length or a playback position.
func timeText(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}

/// "12.4 MB" for download sizes.
func byteCount(_ bytes: UInt64) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
}
