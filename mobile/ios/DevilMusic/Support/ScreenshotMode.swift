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

    /// home, homescroll, search, album, artist, player, clip, lyrics, library, emptylibrary, liked, queue, settings,
    /// download, signin, emptydownloads (the Downloads tab with nothing in it),
    /// sound, stats, downloads (the Downloads tab with made-up items), share (the Share → Deviload sheet) or engine
    /// (real downloads by link: a file through yt-dlp, a YouTube video through the core) or card (a SoundCloud
    /// card read by yt-dlp).
    static let scene: String? = value(after: "-screenshot")
    static let muted = arguments.contains("-mute")
    /// A CI screenshot run: nothing is shared with the widget or the Live Activity.
    static var isActive: Bool { scene != nil }
    static var query: String { value(after: "-query") ?? "Daft Punk" }

    static func ready(_ name: String) {
        guard scene == name,
              let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        try? Data(name.utf8).write(to: folder.appendingPathComponent("screenshot-ready-\(name)"))
    }

    /// Marks a screen ready after a pause (a web page or a sheet that settles on its own).
    static func readyLater(_ name: String, after seconds: UInt64) {
        guard scene == name else { return }
        Task {
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            ready(name)
        }
    }
}

/// Opens the screen the workflow asked for. Each step waits for real content, at most about 45 seconds, and marks
/// the screen ready either way so a slow network gives a picture of the loading state instead of a hung run. The
/// library scenes fill the simulator's own library with a few songs first.
@MainActor
enum ScreenshotDriver {
    static func run(router: Router, player: PlayerModel, library: LibraryStore, downloads: DownloadCenter) async {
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
        case "artist":
            router.tab = .search
            let page = try? await Core.find(ScreenshotMode.query, filter: .artists)
            if let artist = page?.shelves.flatMap(\.items).first(where: { $0.kind == .artist }) {
                router.searchPath.append(Destination.item(artist))
            }
            // The page marks "album" when it has loaded; an artist's page is given time instead.
            ScreenshotMode.readyLater("artist", after: 12)
        case "emptylibrary":
            // Nothing liked, no playlists: what a new listener sees.
            router.tab = .library
            ScreenshotMode.readyLater("emptylibrary", after: 2)
        case "emptydownloads":
            router.tab = .downloads
            ScreenshotMode.readyLater("emptydownloads", after: 2)
        case "clip":
            let songs = await someSongs()
            guard let first = songs.first else { ScreenshotMode.ready("clip"); return }
            player.play(songs, startAt: first)
            player.showFullPlayer = true
            await waitUntil { player.phase != .loading }
            player.clip.show(for: player)
            await waitUntil { player.clip.ready || player.clip.state == .off || player.clip.state.isFailure }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            ScreenshotMode.ready("clip")
        case "player", "lyrics", "queue":
            let songs = await someSongs()
            guard let first = songs.first else { ScreenshotMode.ready(scene); return }
            player.showLyrics = scene == "lyrics"
            player.play(songs, startAt: first)
            player.showFullPlayer = true
            await waitUntil { player.phase != .loading && player.artwork != nil }
            if scene == "lyrics" {
                player.loadLyrics()
                await waitUntil { player.lyrics != .loading && player.lyrics != .idle }
            }
            if scene == "queue" {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                player.showQueue = true
                return
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            ScreenshotMode.ready(scene)
        case "sound":
            let songs = await someSongs()
            guard let first = songs.first else { ScreenshotMode.ready("sound"); return }
            player.play(songs, startAt: first)
            player.showFullPlayer = true
            await waitUntil { player.phase != .loading && player.artwork != nil }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            player.showSound = true
            ScreenshotMode.readyLater("sound", after: 2)
        case "stats":
            // A few listenings spread over the week, so the page has numbers, a chart and top lists.
            let songs = await someSongs()
            for (position, song) in songs.prefix(6).enumerated() {
                for _ in 0...(6 - position) { library.recordListening(song, seconds: 200, duration: 210, skipped: false) }
            }
            router.tab = .library
            router.libraryPath.append(Destination.stats)
        case "library":
            let songs = await someSongs()
            seed(library, with: songs)
            router.tab = .library
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            ScreenshotMode.ready("library")
        case "download":
            let songs = await someSongs()
            seed(library, with: songs)
            if let first = songs.first(where: \.isStreamable) { downloads.save(first) }
            router.tab = .library
            router.libraryPath.append(Destination.downloads)
            // A picture while the song is on its way (or of the reason it stopped).
            await waitUntil { downloads.active.values.contains { $0.phase == .downloading && $0.fraction > 0.05 } || (downloads.active.isEmpty && !downloads.saved.isEmpty) || downloads.message != nil }
            ScreenshotMode.ready("download")
        case "liked":
            let songs = await someSongs()
            seed(library, with: songs)
            router.tab = .library
            router.libraryPath.append(Destination.liked)
            ScreenshotMode.readyLater("liked", after: 3)
        case "homescroll":
            // HomeView scrolls itself once its shelves are there.
            break
        case "settings":
            router.showSettings = true
            // The Downloader section names the yt-dlp and Python versions once the embedded Python answers.
            let store = LinkDownloads.shared
            store.loadVersions()
            await waitUntil { store.versions != nil }
            ScreenshotMode.readyLater("settings", after: 2)
        case "downloads":
            LinkDownloads.shared.showSamples()
            router.tab = .downloads
            ScreenshotMode.readyLater("downloads", after: 2)
        case "share":
            LinkDownloads.shared.showSamples()
            router.tab = .downloads
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            LinkDownloads.shared.shareSample = true
            ScreenshotMode.readyLater("share", after: 2)
        case "engine":
            let store = LinkDownloads.shared
            router.tab = .downloads
            store.screenshotDownload("https://test-videos.co.uk/vids/bigbuckbunny/mp4/h264/360/Big_Buck_Bunny_360_10s_1MB.mp4", mode: .video, quality: .best)
            store.screenshotDownload("https://www.youtube.com/watch?v=jNQXAC9IVRw", mode: .video, quality: .p480)
            store.loadVersions()
            await waitUntil(seconds: 170) { store.jobs.allSatisfy { !$0.isActive } }
            for job in store.jobs { Diagnostics.note("Screenshot download \(job.engine.rawValue) \(job.state.rawValue) \(job.file ?? "") \(job.error ?? "")") }
            ScreenshotMode.ready("engine")
        case "card":
            // A real card read by yt-dlp (title, picture, length from SoundCloud).
            let store = LinkDownloads.shared
            router.tab = .downloads
            store.read("https://soundcloud.com/ethmusic/lostin-powers-she-so-heavy")
            await waitUntil(seconds: 90) { !store.probing }
            if let problem = store.probeError { Diagnostics.note("Screenshot card: \(problem)") }
            ScreenshotMode.readyLater("card", after: 2)
        case "signin":
            router.signIn = .youTube
        default:
            break
        }
    }

    private static func someSongs() async -> [MediaItem] {
        let page = try? await Core.find(ScreenshotMode.query, filter: .songs)
        return page?.shelves.flatMap(\.items).filter(\.isPlayable) ?? []
    }

    /// A few liked songs, a playlist and some history, so the library pages have something to show.
    private static func seed(_ library: LibraryStore, with songs: [MediaItem]) {
        guard !songs.isEmpty else { return }
        for song in songs.prefix(4) where !library.isLiked(song) { library.toggleLike(song) }
        if library.snapshot.playlists.isEmpty { library.makePlaylist(named: "Road Trip", with: Array(songs.prefix(6))) }
        for song in songs.prefix(5).reversed() { library.recordPlay(song) }
    }

    private static func waitUntil(seconds: Int = 45, _ condition: () -> Bool) async {
        var waited = 0
        while !condition() && waited < seconds * 2 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            waited += 1
        }
    }
}
