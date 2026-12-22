import Foundation

/// yt-dlp inside the app: one embedded Python (python/ in the bundle, see scripts/install-python.sh) running
/// python/app/deviload_bridge.py. Calls block a background thread for as long as Python works (a download takes
/// minutes); the interpreter releases its lock while it waits on the network, so a card can be read meanwhile.
/// The yt-dlp that "Update yt-dlp" installed (Application Support) is preferred over the one in the app.
enum PythonEngine {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct Cancelled: Error {}

    private struct Envelope: Decodable {
        let ok: Bool
        let error: String?
        let cancelled: Bool?
    }

    struct Versions: Decodable {
        let version: String
        let python: String
        let updated: Bool
    }

    private static let lock = NSLock()
    private static var started = false
    /// The updated yt-dlp folder the interpreter was configured with ("" for the bundled one), nil before.
    private static var configuredWith: String?

    static var home: URL { Bundle.main.bundleURL.appendingPathComponent("python", isDirectory: true) }
    static var bundledFolder: URL { home.appendingPathComponent("app", isDirectory: true) }
    static var isBundled: Bool { FileManager.default.fileExists(atPath: bundledFolder.appendingPathComponent("deviload_bridge.py").path) }

    /// Application Support/DevilMusic/yt-dlp/<version>: releases installed by "Update yt-dlp".
    static var updatesFolder: URL { Core.dataFolder.appendingPathComponent("yt-dlp", isDirectory: true) }

    private static let updatedKey = "ytdlpUpdatedFolder"
    static var updatedFolder: String? {
        get {
            guard let name = UserDefaults.standard.string(forKey: updatedKey) else { return nil }
            let path = updatesFolder.appendingPathComponent(name, isDirectory: true).path
            return FileManager.default.fileExists(atPath: path + "/yt_dlp/__init__.py") ? path : nil
        }
        set {
            UserDefaults.standard.set(newValue.map { ($0 as NSString).lastPathComponent }, forKey: updatedKey)
            lock.lock()
            configuredWith = nil
            lock.unlock()
        }
    }

    private static var caches: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0] }

    /// Runs `deviload_bridge.<name>(argument)` and returns its JSON answer.
    static func call(_ name: String, _ argument: [String: Any]) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do { continuation.resume(returning: try callNow(name, argument)) } catch { continuation.resume(throwing: error) }
            }
        }
    }

    /// The yt-dlp and Python versions in use.
    static func versions() async throws -> Versions {
        try JSONDecoder().decode(Versions.self, from: try await call("configure", configuration()))
    }

    private static func configuration() -> [String: Any] {
        var argument: [String: Any] = [
            "bundled": bundledFolder.path,
            "cache": caches.appendingPathComponent("yt-dlp", isDirectory: true).path,
        ]
        if let updated = updatedFolder { argument["updated"] = updated }
        return argument
    }

    private static func callNow(_ name: String, _ argument: [String: Any]) throws -> Data {
        guard isBundled else { throw Failure(message: String(localized: "yt-dlp is not part of this build.")) }
        try start()
        lock.lock()
        let wanted = updatedFolder ?? ""
        let needsConfiguring = configuredWith != wanted && name != "configure"
        lock.unlock()
        if needsConfiguring {
            _ = try raw("configure", configuration())
            lock.lock()
            configuredWith = wanted
            lock.unlock()
        }
        let data = try raw(name, argument)
        if name == "configure" {
            lock.lock()
            configuredWith = wanted
            lock.unlock()
        }
        return data
    }

    private static func start() throws {
        lock.lock()
        defer { lock.unlock() }
        if started { return }
        let cache = caches.appendingPathComponent("python", isDirectory: true)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        if let failure = dm_python_start(home.path, bundledFolder.path, cache.path) {
            defer { free(failure) }
            let text = String(cString: failure)
            Diagnostics.note("Python did not start: \(text)")
            throw Failure(message: String(localized: "yt-dlp could not start: \(text)"))
        }
        started = true
    }

    private static func raw(_ name: String, _ argument: [String: Any]) throws -> Data {
        let json = String(data: try JSONSerialization.data(withJSONObject: argument), encoding: .utf8) ?? "{}"
        guard let answer = dm_python_call(name, json) else { throw Failure(message: String(localized: "yt-dlp stopped unexpectedly")) }
        defer { free(answer) }
        let data = Data(String(cString: answer).utf8)
        let envelope = try JSONDecoder().decode(Envelope.self, from: data)
        if envelope.ok { return data }
        if envelope.cancelled == true { throw Cancelled() }
        throw Failure(message: envelope.error.map(ErrorText.site) ?? String(localized: "yt-dlp could not read this link."))
    }
}

/// What deviload_bridge.py answers about a link (probe) or a finished download.
struct PythonPlan: Decodable, Equatable {
    let kind: String
    let compatible: Bool
    let height: Int?
    let format: String?
    let video: String?
    let audio: String?
    let ext: String?
}

struct PythonSummary: Decodable {
    let title: String
    let uploader: String
    let site: String
    let duration: Double?
    let thumbnail: String
    let heights: [Int]
    let video: PythonPlan?
    let audio: PythonPlan?
    let count: Int?
    let files: [String]?
    let plan: PythonPlan?
}

/// One line of a download's progress file.
struct PythonProgress: Decodable {
    let status: String
    let part: Int?
    let parts: Int?
    let downloaded: Double?
    let total: Double?
    let speed: Double?
    let eta: Double?
}
