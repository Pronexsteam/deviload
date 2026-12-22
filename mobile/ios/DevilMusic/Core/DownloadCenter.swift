import SwiftUI

/// Songs saved on the iPhone. The core downloads them one at a time (offline.rs, under playback's own pace and
/// cooldown) and reports progress through `DownloadBridge`; this publishes it for the rings on rows and buttons.
/// The folder is kept out of iCloud backups: the songs can always be downloaded again.
@MainActor
final class DownloadCenter: ObservableObject {
    struct Progress: Equatable {
        var phase: DownloadPhase
        /// 0...1 while downloading.
        var fraction: Double
    }

    /// Songs waiting or downloading.
    @Published private(set) var active: [String: Progress] = [:]
    /// Saved songs, newest first.
    @Published private(set) var saved: [DownloadedSong] = []
    @Published var message: String?

    private var files: [String: DownloadedSong] = [:]
    /// What each waiting or downloading song is, for its row.
    private var pending: [String: MediaItem] = [:]
    private var bridge: DownloadBridge?

    var totalBytes: UInt64 { saved.reduce(0) { $0 + $1.sizeBytes } }

    func begin() {
        let bridge = DownloadBridge(center: self)
        self.bridge = bridge
        setDownloadObserver(observer: bridge)
        keepOutOfBackup()
        Task { await reload() }
    }

    func progress(of id: String) -> Progress? { active[id] }
    func item(for id: String) -> MediaItem? { pending[id] ?? files[id]?.item }
    func isSaved(_ id: String) -> Bool { files[id] != nil }

    /// The saved file, when it is still there: AVPlayer plays it without the network.
    func fileURL(for id: String) -> URL? {
        guard let song = files[id], FileManager.default.fileExists(atPath: song.filePath) else { return nil }
        return URL(fileURLWithPath: song.filePath)
    }

    /// The saved file's real length in seconds (read by the core from the file's own index).
    func lengthSeconds(for id: String) -> Double? { files[id]?.durationMs.map { Double($0) / 1000 } }

    /// The saved cover of a saved song, for showing it offline.
    func coverURL(for id: String) -> URL? { files[id]?.coverPath.map { URL(fileURLWithPath: $0) } }

    func save(_ item: MediaItem) {
        guard item.isStreamable, files[item.id] == nil, active[item.id] == nil else { return }
        active[item.id] = Progress(phase: .queued, fraction: 0)
        pending[item.id] = item
        Task {
            do {
                if try await download(item: item) == false { await refresh([item.id]) }
            } catch {
                active[item.id] = nil
                message = Core.message(for: error)
            }
        }
    }

    func saveAll(_ items: [MediaItem]) { items.forEach(save) }

    /// Stops a waiting or downloading song, or deletes a saved one.
    func delete(_ id: String) {
        active[id] = nil
        Task {
            _ = try? await removeDownload(id: id)
            await reload()
        }
    }

    func reload() async {
        guard let list = try? await downloads() else { return }
        saved = list
        files = Dictionary(list.map { ($0.item.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Asks the core where the given songs stand (after a restart, or when a song was already queued).
    func refresh(_ ids: [String]) async {
        guard let states = try? await downloadStates(ids: ids) else { return }
        for id in ids where states.first(where: { $0.id == id }) == nil { active[id] = nil }
        for state in states {
            switch state.phase {
            case .saved: active[state.id] = nil
            case .queued: active[state.id] = Progress(phase: .queued, fraction: 0)
            case .downloading: active[state.id] = Progress(phase: .downloading, fraction: state.total > 0 ? Double(state.received) / Double(state.total) : 0)
            }
        }
        await reload()
    }

    fileprivate func progressed(id: String, received: UInt64, total: UInt64) {
        let fraction = total > 0 ? min(1, Double(received) / Double(total)) : 0
        // Every view that shows a download redraws when this changes: steps of 3% are smooth enough and keep menus
        // that are open meanwhile still.
        if let old = active[id], old.phase == .downloading, fraction - old.fraction < 0.03, fraction < 1 { return }
        active[id] = Progress(phase: .downloading, fraction: fraction)
    }

    fileprivate func finished(id: String, error: String?) {
        active[id] = nil
        if let error, error != "Cancelled" { message = ErrorText.localized(error) }
        Task {
            await reload()
            keepOutOfBackup()
        }
    }

    private func keepOutOfBackup() {
        guard let path = try? offlineFolder() else { return }
        var folder = URL(fileURLWithPath: path, isDirectory: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}

/// The core's download observer. It is called on the core's download thread and hands each event to the main actor.
final class DownloadBridge: DownloadObserver, @unchecked Sendable {
    private weak var center: DownloadCenter?

    init(center: DownloadCenter) { self.center = center }

    func progress(id: String, received: UInt64, total: UInt64) {
        Task { @MainActor [weak self] in self?.center?.progressed(id: id, received: received, total: total) }
    }

    func finished(id: String, error: String?) {
        Task { @MainActor [weak self] in self?.center?.finished(id: id, error: error) }
    }
}
