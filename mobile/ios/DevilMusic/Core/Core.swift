import Foundation

/// The Rust core (mobile/core), as the app uses it. The generated bindings (Generated/DevilMusicCore.swift) are
/// free functions compiled into this module; this facade gives them app-level names, picks the catalog language
/// and keeps the data folder in one place. Every call is a deliberate action of the listener: nothing here
/// retries on its own, and a `CoreError.Limited` means waiting, never asking again sooner.
enum Core {
    /// "en", "ru" or "es": the languages the catalog answers in (others fall back to English).
    static var language: String {
        let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        return ["en", "ru", "es"].contains(code) ? code : "en"
    }

    /// Application Support/DevilMusic: the visitor session and, later, saved songs.
    static var dataFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("DevilMusic", isDirectory: true)
    }

    /// Starts the core. A failure is written to Documents/devil-music-error.txt, which the Files app shows.
    static func launch() {
        do {
            try start(dataDir: dataFolder.path)
        } catch {
            StartupNote.write("The music core did not start: \(error.localizedDescription)")
        }
    }

    static func warmUp() async { await prepare() }

    /// The home shelves; with `account` and a saved YouTube sign-in, the listener's own.
    static func home(account: Bool = false) async throws -> HomeFeed {
        try await homeFeed(language: language, account: account)
    }

    /// The home at once from what is kept (no request), or nil before the core started.
    static func homeNow(account: Bool) -> HomePage? {
        try? homePageCached(language: language, account: account)
    }

    /// The home composed as on the desktop; `force` refreshes the catalog shelves now.
    static func homeFresh(account: Bool, force: Bool) async throws -> HomePage {
        try await homePage(language: language, account: account, force: force)
    }

    /// The YouTube song for a Spotify song of a synced list (one search, remembered by the core).
    static func match(_ item: MediaItem) async throws -> MediaItem? {
        try await matchSong(key: item.id, title: item.title, artists: item.artists, durationSeconds: item.durationSeconds, language: language)
    }

    static func find(_ query: String, filter: SearchFilter = .all) async throws -> CatalogPage {
        try await search(query: query, filter: filter, language: language, continuation: nil)
    }

    static func ideas(for query: String) async throws -> [String] {
        try await suggestions(query: query, language: language)
    }

    static func page(for item: MediaItem) async throws -> CatalogPage {
        try await openItem(kind: item.kind, id: item.id, language: language, account: false)
    }

    static func page(for link: BrowseLink) async throws -> CatalogPage {
        try await openLink(link: link, language: language)
    }

    /// The song through the core's local relay. `refresh` asks for a new link after the old one failed.
    static func audio(for id: String, refresh: Bool = false) async throws -> StreamInfo {
        try await stream(id: id, refresh: refresh)
    }

    static func stopWaiting() { cancelStream() }

    /// Gets the next song ready ahead, at the core's background pace.
    static func preload(_ id: String) async throws { try await preloadStream(id: id) }

    /// The song's music video id (paired by YouTube Music, else found once by a video search), nil when none.
    static func clipID(for item: MediaItem) async throws -> String? {
        try await clipForSong(item: item, language: language)
    }

    /// The music video: its HLS playlist, else an MP4 through the local relay (720 lines at most: sharp on a
    /// phone, light on its battery).
    static func clip(_ videoID: String) async throws -> ClipStream {
        try await clipStream(videoId: videoID, maxHeight: 720)
    }

    /// The MP4 of a music video whose HLS playlist would not play (no new request to YouTube), nil when none.
    static func clipFile(_ videoID: String) throws -> ClipStream? {
        try clipFallback(videoId: videoID)
    }

    static func words(title: String, artist: String, duration: Double) async throws -> Lyrics? {
        try await lyrics(title: title, artist: artist, durationSeconds: duration)
    }

    /// Word-by-word timing for lyrics timed by line only (Better Lyrics, then Unison), nil when neither has it.
    static func wordLines(title: String, artist: String, duration: Double, videoID: String?, lyrics found: Lyrics) async throws -> [LyricLine]? {
        try await wordLyrics(title: title, artist: artist, durationSeconds: duration, videoId: videoID, plain: found.plain, lines: found.lines)
    }

    /// A cover address at about `points` × the screen scale pixels.
    static func art(_ url: String, points: CGFloat, scale: CGFloat) -> URL? {
        artCandidates(url, points: points, scale: scale).first
    }

    /// The addresses to try for a cover, best first (a large YouTube still may not exist; then the next one).
    static func artCandidates(_ url: String, points: CGFloat, scale: CGFloat) -> [URL] {
        artCandidates(url, pixels: points * scale)
    }

    static func artCandidates(_ url: String, pixels: CGFloat) -> [URL] {
        guard !url.isEmpty else { return [] }
        let size = UInt32(max(64, min(2048, pixels.rounded(.up))))
        return artworkCandidates(url: url, size: size).compactMap(URL.init(string:))
    }

    /// Words for an error in the listener's language, from the core's own message when it has one.
    static func message(for error: Error) -> String {
        if let core = error as? CoreError {
            switch core {
            case .Limited(let message), .Failed(let message): return ErrorText.localized(message)
            case .NotStarted: return String(localized: "Devil Music is still starting")
            case .Cancelled: return String(localized: "Cancelled")
            }
        }
        return error.localizedDescription
    }
}

/// Documents/devil-music-error.txt: why the app could not start, readable on the phone in the Files app.
enum StartupNote {
    static func write(_ text: String) {
        guard let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let stamp = ISO8601DateFormatter().string(from: Date())
        let note = "Devil Music (native) at \(stamp):\n\(text)\n"
        try? note.write(to: folder.appendingPathComponent("devil-music-error.txt"), atomically: true, encoding: .utf8)
    }
}
