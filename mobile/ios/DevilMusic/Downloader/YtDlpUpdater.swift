import CryptoKit
import Foundation

/// "Update yt-dlp" in Settings: the newest yt-dlp release's pure-Python build (the `yt-dlp` zipapp from
/// github.com/yt-dlp/yt-dlp/releases), checked against the release's SHA2-256SUMS, unpacked into
/// Application Support/DevilMusic/yt-dlp/<version> and used instead of the one in the app from then on.
enum YtDlpUpdater {
    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
        }

        let tagName: String
        let assets: [Asset]
    }

    private static let latest = URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!

    /// Installs the newest release unless it is `skipping`; returns the version installed, nil when up to date.
    static func install(skipping current: String?) async throws -> String? {
        var request = URLRequest(url: latest)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DevilMusic-iOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw failure(String(localized: "GitHub did not answer. Try again later.")) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let release = try decoder.decode(Release.self, from: data)
        let version = release.tagName
        if let current, current == version { return nil }
        guard version.range(of: #"^[0-9][0-9A-Za-z.\-]*$"#, options: .regularExpression) != nil,
              let program = release.assets.first(where: { $0.name == "yt-dlp" }),
              let sums = release.assets.first(where: { $0.name == "SHA2-256SUMS" }),
              trusted(program.browserDownloadUrl), trusted(sums.browserDownloadUrl) else {
            throw failure(String(localized: "This yt-dlp release has no file for this app."))
        }

        let (sumsData, sumsResponse) = try await URLSession.shared.data(from: sums.browserDownloadUrl)
        guard (sumsResponse as? HTTPURLResponse)?.statusCode == 200, let sumsText = String(data: sumsData, encoding: .utf8) else {
            throw failure(String(localized: "GitHub did not answer. Try again later."))
        }
        let expected = sumsText.split(whereSeparator: \.isNewline).compactMap { line -> String? in
            let parts = line.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count == 2, parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "*")) == "yt-dlp" else { return nil }
            return parts[0].lowercased()
        }.first
        guard let expected, expected.count == 64 else { throw failure(String(localized: "This yt-dlp release has no file for this app.")) }

        let (downloaded, programResponse) = try await URLSession.shared.download(from: program.browserDownloadUrl)
        defer { try? FileManager.default.removeItem(at: downloaded) }
        guard (programResponse as? HTTPURLResponse)?.statusCode == 200 else { throw failure(String(localized: "GitHub did not answer. Try again later.")) }
        guard try sha256(of: downloaded) == expected else {
            throw failure(String(localized: "The downloaded yt-dlp did not match its checksum and was not installed."))
        }

        let folder = PythonEngine.updatesFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let archive = folder.appendingPathComponent("yt-dlp-\(version).zip")
        try? FileManager.default.removeItem(at: archive)
        try FileManager.default.moveItem(at: downloaded, to: archive)
        defer { try? FileManager.default.removeItem(at: archive) }
        let target = folder.appendingPathComponent(version, isDirectory: true)
        _ = try await PythonEngine.call("install_update", ["zip": archive.path, "target": target.path])
        PythonEngine.updatedFolder = target.path
        // Older updates go: the next call to yt-dlp reloads it from the new folder.
        if let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            for name in names where name != version && !name.hasSuffix(".zip") {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
        return version
    }

    private static func trusted(_ url: URL) -> Bool {
        url.scheme == "https" && url.host == "github.com" && url.path.hasPrefix("/yt-dlp/yt-dlp/releases/download/")
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func failure(_ message: String) -> Error { PythonEngine.Failure(message: message) }
}
