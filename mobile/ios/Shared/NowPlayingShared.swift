import Foundation
#if canImport(ActivityKit)
import ActivityKit
#endif

/// What the app shares with its widget and Live Activity: the song playing and the songs played before it, in a
/// small JSON file (and a cover picture) in the App Group container. Compiled into the app and the widget.
///
/// Sideloading re-signs the app with the listener's own team, and the tools may rename App Group identifiers
/// (AltStore and SideStore append the team id and rewrite the `ALTAppGroups` list in Info.plist). So the group is
/// not a constant: it is read from `ALTAppGroups`, then the name the project declares is tried. When no group
/// container is granted (Sideloadly without app groups, a free account at its limit), the app simply does not
/// write, and the widget shows its "open Devil Music" placeholder.
struct SharedSong: Codable, Hashable {
    var id: String
    var title: String
    var artist: String
}

struct SharedNowPlaying: Codable {
    var song: SharedSong?
    var isPlaying: Bool
    var recent: [SharedSong]
    var updated: Date

    static let fileName = "now-playing.json"
    static let coverName = "now-playing-cover.jpg"
    /// The App Group the project declares (project.yml, both targets' entitlements).
    static let declaredGroup = "group.com.deviload.music.native"

    /// The App Group container, when the signer granted one.
    static var container: URL? {
        let listed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for group in listed + [declaredGroup] {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return url }
        }
        return nil
    }

    static func read() -> SharedNowPlaying? {
        guard let url = container?.appendingPathComponent(fileName), let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(SharedNowPlaying.self, from: data)
    }

    func write() {
        guard let url = Self.container?.appendingPathComponent(Self.fileName) else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static var coverURL: URL? { container?.appendingPathComponent(coverName) }
}

#if canImport(ActivityKit)
/// The Live Activity of the song playing: its title and artist, and whether it plays, with the time it started
/// so the system can draw the progress itself (no update every second).
@available(iOS 16.1, *)
struct NowPlayingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var isPlaying: Bool
        /// When the song would have started had it played without pause at this speed; nil while paused.
        var startedAt: Date?
        var duration: Double
        var elapsed: Double
    }
}
#endif
