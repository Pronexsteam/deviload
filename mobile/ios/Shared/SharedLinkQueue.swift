import Foundation

/// Links shared to Deviload (the share extension) waiting for the app: a small JSON list in the App Group
/// container, which the app empties when it starts or comes to the front. The extension also opens the app with
/// devilmusic://download?url=…&mode=…&id=…; the id keeps a link that arrives both ways from being downloaded twice.
/// Compiled into the app, the widget and the share extension.
struct SharedLink: Codable, Hashable {
    var id: String
    var url: String
    /// "video" or "audio".
    var mode: String
    var added: Date
}

enum SharedLinkQueue {
    static let fileName = "deviload-queue.json"
    /// The App Group the project declares; sideloading tools may rename it (see SharedNowPlaying.container).
    static let declaredGroup = "group.com.deviload.music.native"

    static var container: URL? {
        let listed = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        for group in listed + [declaredGroup] {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return url }
        }
        return nil
    }

    private static var file: URL? { container?.appendingPathComponent(fileName) }

    /// Adds a link; false when there is no App Group container to write to.
    @discardableResult
    static func add(_ link: SharedLink) -> Bool {
        guard let file else { return false }
        var written = false
        coordinate(file) { url in
            var links = read(url)
            links.removeAll { $0.id == link.id }
            links.append(link)
            written = write(links.suffix(50), to: url)
        }
        return written
    }

    /// Every waiting link, oldest first; the list is emptied.
    static func take() -> [SharedLink] {
        guard let file else { return [] }
        var links: [SharedLink] = []
        coordinate(file) { url in
            links = read(url)
            if !links.isEmpty { try? FileManager.default.removeItem(at: url) }
        }
        return links
    }

    private static func coordinate(_ file: URL, _ body: (URL) -> Void) {
        var error: NSError?
        NSFileCoordinator().coordinate(writingItemAt: file, options: .forMerging, error: &error) { body($0) }
        if error != nil { body(file) }
    }

    private static func read(_ url: URL) -> [SharedLink] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode([SharedLink].self, from: data)) ?? []
    }

    private static func write<S: Sequence>(_ links: S, to url: URL) -> Bool where S.Element == SharedLink {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(Array(links)) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    /// devilmusic://download?url=…&mode=…&id=…
    static func appURL(for link: SharedLink) -> URL? {
        var parts = URLComponents()
        parts.scheme = "devilmusic"
        parts.host = "download"
        parts.queryItems = [URLQueryItem(name: "url", value: link.url), URLQueryItem(name: "mode", value: link.mode), URLQueryItem(name: "id", value: link.id)]
        return parts.url
    }

    /// The link of a devilmusic://download address.
    static func link(from url: URL) -> SharedLink? {
        guard url.scheme == "devilmusic", url.host == "download",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let link = items.first(where: { $0.name == "url" })?.value, !link.isEmpty else { return nil }
        let mode = items.first(where: { $0.name == "mode" })?.value ?? ""
        let id = items.first(where: { $0.name == "id" })?.value ?? UUID().uuidString
        return SharedLink(id: id, url: link, mode: mode, added: Date())
    }
}
