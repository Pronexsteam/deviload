import Foundation

/// Launch arguments the CI simulator run uses to open a screen for its screenshot (`-screenshot <name>`), with
/// `-query <text>` for what to search and `-mute` to keep the simulator silent. Without `-screenshot` none of
/// this does anything. When a screen has its content, the app writes Documents/screenshot-ready-<name>, which
/// the workflow waits for before it takes the picture.
enum ScreenshotMode {
    private static let arguments = ProcessInfo.processInfo.arguments

    private static func value(after flag: String) -> String? {
        guard let at = arguments.firstIndex(of: flag), arguments.indices.contains(at + 1) else { return nil }
        return arguments[at + 1]
    }

    /// home, search, album, player or lyrics.
    static let scene: String? = value(after: "-screenshot")
    static let muted = arguments.contains("-mute")
    static var query: String { value(after: "-query") ?? "Daft Punk" }

    static func ready(_ name: String) {
        guard scene == name,
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? Data(name.utf8).write(to: folder.appendingPathComponent("screenshot-ready-\(name)"))
    }
}

/// Opens the screen the workflow asked for. Each step waits for real content, at most about 45 seconds, and marks
/// the screen ready either way so a slow network gives a picture of the loading state instead of a hung run.
@MainActor
enum ScreenshotDriver {
    static func run(router: Router, player: PlayerModel) async {
        guard let scene = ScreenshotMode.scene else { return }
        switch scene {
        case "search":
            router.tab = .search
            router.searchText = ScreenshotMode.query
            router.submittedQuery = ScreenshotMode.query
        case "album":
            router.tab = .search
            let page = try? await Core.find(ScreenshotMode.query, filter: .albums)
            if let album = page?.shelves.flatMap(\.items).first(where: { $0.kind == .album }) {
                router.searchPath.append(Destination.item(album))
            } else {
                ScreenshotMode.ready("album")
            }
        case "player", "lyrics":
            let page = try? await Core.find(ScreenshotMode.query, filter: .songs)
            let songs = page?.shelves.flatMap(\.items).filter(\.isPlayable) ?? []
            guard let first = songs.first else { ScreenshotMode.ready(scene); return }
            player.showLyrics = scene == "lyrics"
            player.play(songs, startAt: first)
            player.showFullPlayer = true
            await waitUntil { player.phase != .loading && player.artwork != nil }
            if scene == "lyrics" {
                player.loadLyrics()
                await waitUntil { player.lyrics != .loading && player.lyrics != .idle }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            ScreenshotMode.ready(scene)
        default:
            break
        }
    }

    private static func waitUntil(_ condition: () -> Bool) async {
        var waited = 0
        while !condition() && waited < 90 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            waited += 1
        }
    }
}
