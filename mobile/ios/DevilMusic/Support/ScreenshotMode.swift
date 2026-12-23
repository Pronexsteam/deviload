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
        // The content is there; the covers come after it. The screen is ready when no picture is on its way any
        // more, or after ten seconds at most.
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            var waited = 0
            while !ImagePipeline.shared.isIdle && waited < 20 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                waited += 1
            }
            try? Data(name.utf8).write(to: folder.appendingPathComponent("screenshot-ready-\(name)"))
        }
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
            // NASA's own clips: a file from its picture library through yt-dlp, a YouTube video through the core.
            store.screenshotDownload("https://images-assets.nasa.gov/video/GSFC_20170419_EarthFleet_m12586_2017/GSFC_20170419_EarthFleet_m12586_2017~small.mp4", mode: .video, quality: .best)
            store.screenshotDownload("https://www.youtube.com/watch?v=4czjS9h4Fpg", mode: .video, quality: .p480)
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

    /// Well-known songs for the pictures, by their YouTube Music ids, with the catalogue's own covers. Nothing is searched,
    /// so the pictures do not depend on what a search returns that day; the covers load from the network.
    private struct Hit {
        let id: String
        let title: String
        let artists: [String]
        let seconds: UInt32
        let cover: String
    }

    private static let hits: [Hit] = [
        Hit(id: "J7p4bzqLvCw", title: "Blinding Lights", artists: ["The Weeknd"], seconds: 202, cover: "https://yt3.googleusercontent.com/R_cjQK3wwLPEzri1jerx-79zgzGocoKvwGU3NMONaTsaMM0Idd641pfB8r5jgfpn6I8JAoFtf9RBIcI=w544-h544-l90-rj"),
        Hit(id: "OsfAnsMY21M", title: "Levitating", artists: ["Dua Lipa"], seconds: 204, cover: "https://yt3.googleusercontent.com/UpJ_IhBqyhQV9b2UGcDxxWDm14kRQ2eY1o9S96AGsbE7Ol8isbpbPA0Yefvg8S8ZGAX9L1g4xaj21zVJ=w544-h544-l90-rj"),
        Hit(id: "nujn6wbr-e8", title: "As It Was", artists: ["Harry Styles"], seconds: 168, cover: "https://yt3.googleusercontent.com/F618Qwn2yRlYhCqlMtEMnFHajg4rGZSGeWOF4ro7l3I9R6y7aGfowqqiNQqj6CgVR0yepTK6T5aRSfAF=w544-h544-l90-rj"),
        Hit(id: "4D7u5KF7SP8", title: "Get Lucky (feat. Pharrell Williams and Nile Rodgers)", artists: ["Daft Punk", "Pharrell Williams", "Nile Rodgers"], seconds: 370, cover: "https://yt3.googleusercontent.com/N55arCGj69gtw6thXK8JUPisxoVYiwuIEQ7I6SGlkEyNcSJ7xIWPe76Vuu1SiUqRyx5w9qvR_zV8fV3CWQ=w544-h544-l90-rj"),
        Hit(id: "WKZO-CWeOVA", title: "BIRDS OF A FEATHER", artists: ["Billie Eilish"], seconds: 211, cover: "https://yt3.googleusercontent.com/mXJjWX4E6Gpr03CUYl18PdVXlczmoL2Tm-LEBGafIr_8smlHnl8AHniJu0_7Y80e-aeloJxcryQQx0ZJ=w544-h544-l90-rj"),
        Hit(id: "BSTsnWoslP4", title: "Bohemian Rhapsody", artists: ["Queen"], seconds: 355, cover: "https://yt3.googleusercontent.com/nLn1gxvYiZqzXOY9HyUXVXbFtmR5nhY8sDpbvBT1aw-Ejjsz__Nz90sZoc4nZgff2sf8WjowuVRVBlBTww=w544-h544-l90-rj"),
        Hit(id: "3_g2un5M350", title: "Starboy (feat. Daft Punk)", artists: ["The Weeknd"], seconds: 231, cover: "https://yt3.googleusercontent.com/dcxXIIlest09vnvKznWM9VWQXu1EL7lKxBzXGzwgmVjmMNBm1dEWT_0qn1xrEZYyKF_qRE1TLq8P_JY_mQ=w544-h544-l90-rj"),
        Hit(id: "Kx7B-XvmFtE", title: "Believer", artists: ["Imagine Dragons"], seconds: 205, cover: "https://yt3.googleusercontent.com/weYQWfEwWNPOuAm34geXN1LkSYPlsJay78NnQgHC3PKsyZcdvBHIsMtqoFh3rioA4XgMdHMQd3h6vH6mbA=w544-h544-l90-rj"),
        Hit(id: "XqoanTj5pNY", title: "Someone Like You", artists: ["Adele"], seconds: 286, cover: "https://yt3.googleusercontent.com/ep9CisZ7lNiZJk7zYAdBcT0TUgs898yKs87UT98q3byr3aaNnF-KzHr0T66X41RqAkuCcY7kUYZnd2BL=w544-h544-l90-rj"),
        Hit(id: "7CTJcHjkq0E", title: "Billie Jean", artists: ["Michael Jackson"], seconds: 294, cover: "https://yt3.googleusercontent.com/R7pwf7-lcPvK3dxv8jMkUd4SlbVmrM-nZOFEJqnHGLQFBl4lqj1gyeWSFO5X9HZxgUhTh4KM8n0l7j_k=w544-h544-l90-rj"),
    ]

    private static func someSongs() async -> [MediaItem] {
        var songs: [MediaItem] = []
        for hit in hits {
            // The same initialiser as LocalLibrary and Models use.
            songs.append(MediaItem(id: hit.id, kind: .song, title: hit.title, subtitle: hit.artists.joined(separator: ", "), artists: hit.artists,
                                   artworkUrl: hit.cover, durationSeconds: hit.seconds, videoId: nil))
        }
        return songs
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
