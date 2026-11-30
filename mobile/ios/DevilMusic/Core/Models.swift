import SwiftUI

/// Where a card leads inside a tab's navigation stack.
enum Destination: Hashable {
    case item(MediaItem)
    case link(BrowseLink, title: String)
}

enum AppTab: Hashable { case home, search, library }

/// The tabs' navigation paths and the search text, kept outside the views so the screenshot mode can drive them.
@MainActor
final class Router: ObservableObject {
    @Published var tab: AppTab = .home
    @Published var homePath = NavigationPath()
    @Published var searchPath = NavigationPath()
    @Published var libraryPath = NavigationPath()
    @Published var searchText = ""
    /// The query the results show; set when the listener submits a search.
    @Published var submittedQuery = ""
}

extension MediaItem {
    /// The artist line for the player and lyrics lookups: the linked artists, else the subtitle's first part.
    var artistLine: String {
        if !artists.isEmpty { return artists.joined(separator: ", ") }
        return subtitle.components(separatedBy: " · ").first ?? subtitle
    }

    var isPlayable: Bool { kind == .song }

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
    /// The app's red, used sparingly (#ff2d55).
    static let devil = Color(red: 1, green: 0.176, blue: 0.333)
}

/// "3:05" for a song length or a playback position.
func clock(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let hours = total / 3600, minutes = (total % 3600) / 60, rest = total % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest) : String(format: "%d:%02d", minutes, rest)
}
