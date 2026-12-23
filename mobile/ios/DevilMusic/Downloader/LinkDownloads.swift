import AVFoundation
import SwiftUI
import UIKit
import UserNotifications

/// Picture or sound.
enum LinkMode: String, Codable {
    case video, audio
}

/// The picture height asked for a video; "Best" is the sharpest an iPhone can save.
enum LinkQuality: Int, Codable, CaseIterable, Identifiable {
    case best = 0
    case p1080 = 1080
    case p720 = 720
    case p480 = 480

    var id: Int { rawValue }

    var label: String {
        self == .best ? String(localized: "Best") : "\(rawValue)p"
    }
}

/// Who downloads a link: the music core (YouTube) or yt-dlp (every other site).
enum LinkEngine: String, Codable {
    case youtube, ytdlp
}

/// The card shown after a link is pasted.
struct LinkPreview: Equatable {
    var url: String
    var engine: LinkEngine
    var videoID: String?
    var title: String
    var uploader: String
    var site: String
    var duration: Double?
    var thumbnail: String
    var heights: [Int]
    /// False when the site offers nothing an iPhone can play or join for that kind (the file is kept as it is).
    var videoCompatible: Bool
    var audioCompatible: Bool
    var hasVideo: Bool
    /// Videos in the post (only the first is downloaded).
    var count: Int
}

/// One download of the Downloads tab.
struct LinkJob: Codable, Identifiable, Equatable {
    enum State: String, Codable {
        case queued, running, paused, failed, finished, cancelled
    }

    var id: String
    var url: String
    var engine: LinkEngine
    var videoID: String?
    var mode: LinkMode
    var quality: LinkQuality
    var title: String
    var uploader: String = ""
    var site: String = ""
    var thumbnail: String = ""
    var duration: Double?
    var state: State = .queued
    var fraction: Double = 0
    var received: UInt64 = 0
    var total: UInt64 = 0
    /// Bytes a second, while running.
    var speed: Double = 0
    var eta: Double?
    /// "Joining picture and sound" and the like, while running.
    var step: String?
    /// The saved file's name in Documents/Deviload.
    var file: String?
    var size: UInt64 = 0
    var height: Int = 0
    var error: String?
    /// Kept as the site offers it (an iPhone may not play it).
    var keptAsIs = false
    /// Paused because iOS stopped the app's background time: continues when the app is back.
    var resumeOnReturn = false
    var created = Date()
    var finished: Date?

    var isActive: Bool { state == .queued || state == .running || state == .paused }
}

/// The Downloads tab's store: a link in, a preview card, then the queue of downloads, one at a time. YouTube links
/// go to the music core (its cooldown and pace), everything else to yt-dlp in the app's own Python. Finished files
/// land in Documents/Deviload, which the Files app shows under Devil Music; the work in progress stays in
/// Application Support/DevilMusic/link-work until it is done.
///
/// iOS gives an app a short while in the background: a download keeps going then (and as long as music plays), is
/// paused when the time runs out (the `.part` files stay), and continues when the app is back. A download that
/// finishes in the background says so with a notification.
@MainActor
final class LinkDownloads: ObservableObject {
    static let shared = LinkDownloads()

    @Published private(set) var jobs: [LinkJob] = []
    @Published var link = ""
    @Published private(set) var preview: LinkPreview?
    @Published private(set) var probing = false
    @Published var probeError: String?
    @Published var quality: LinkQuality = .best
    /// A web address is on the clipboard (seen without reading it, so iOS asks nothing until a tap).
    @Published var clipboardOffer = false
    @Published var banner: String?
    @Published private(set) var versions: PythonEngine.Versions?
    @Published private(set) var updating = false
    @Published var updateMessage: String?
    /// The Share → Deviload sheet over the tab, for its CI screenshot.
    @Published var shareSample = false

    private var runningID: String?
    private var runTask: Task<Void, Never>?
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var clipboardChange = -1
    private var lastSample: (time: Date, bytes: UInt64)?
    private var probeTask: Task<Void, Never>?
    private var started = false
    private var samples = false
    /// iOS ended the background time: nothing new starts until the app is back.
    private var suspended = false

    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Deviload", isDirectory: true)
    }

    static var workFolder: URL { Core.dataFolder.appendingPathComponent("link-work", isDirectory: true) }
    private var stateFile: URL { Core.dataFolder.appendingPathComponent("link-downloads.json") }

    func fileURL(_ job: LinkJob) -> URL? {
        guard let file = job.file else { return nil }
        let url = Self.folder.appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: Start, links shared from other apps

    func begin() {
        guard !started else { return }
        started = true
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: Self.workFolder, withIntermediateDirectories: true)
        setMediaObserver(observer: MediaProgressBridge())
        if ScreenshotMode.isActive { return }
        load()
        // What was running when the app stopped continues from its .part files.
        for index in jobs.indices where jobs[index].state == .running || jobs[index].state == .paused {
            jobs[index].state = .queued
            jobs[index].resumeOnReturn = false
        }
        collectShared()
        runNext()
    }

    /// Takes the links the share extension left in the App Group.
    func collectShared() {
        guard !samples else { return }
        for shared in SharedLinkQueue.take() { accept(shared) }
    }

    /// A link from the share extension (its queue, or devilmusic://download): downloaded at once in the mode
    /// chosen there, else shown as a card.
    func accept(_ shared: SharedLink) {
        guard !jobs.contains(where: { $0.id == shared.id }) else { return }
        if let mode = LinkMode(rawValue: shared.mode) {
            enqueue(text: shared.url, mode: mode, quality: quality, id: shared.id)
        } else {
            link = shared.url
            read(shared.url)
        }
    }

    // MARK: The card

    func read(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        probeTask?.cancel()
        probeError = nil
        guard !text.isEmpty else { preview = nil; return }
        link = text
        probing = true
        probeTask = Task {
            do {
                let found = try await Self.probe(text)
                guard !Task.isCancelled else { return }
                preview = found
                probing = false
            } catch {
                guard !Task.isCancelled else { return }
                preview = nil
                probing = false
                probeError = Self.words(for: error)
            }
        }
    }

    func clearPreview() {
        probeTask?.cancel()
        preview = nil
        probeError = nil
        probing = false
        link = ""
    }

    private static func probe(_ text: String) async throws -> LinkPreview {
        switch linkRoute(text: text) {
        case .youTube(let videoID, let url):
            let info = try await mediaInfo(videoId: videoID)
            return LinkPreview(url: url, engine: .youtube, videoID: videoID, title: info.title, uploader: info.uploader, site: "YouTube",
                               duration: info.durationSeconds.map { Double($0) }, thumbnail: info.thumbnailUrl, heights: info.heights.map(Int.init),
                               videoCompatible: !info.heights.isEmpty, audioCompatible: info.hasSound, hasVideo: !info.heights.isEmpty, count: 1)
        case .site(let url, let host):
            let data = try await PythonEngine.call("probe", ["url": url])
            let summary = try JSONDecoder().decode(PythonSummary.self, from: data)
            return LinkPreview(url: url, engine: .ytdlp, videoID: nil, title: summary.title, uploader: summary.uploader,
                               site: summary.site.isEmpty ? host : summary.site, duration: summary.duration, thumbnail: summary.thumbnail,
                               heights: summary.heights, videoCompatible: summary.video?.compatible ?? false,
                               audioCompatible: summary.audio?.compatible ?? false, hasVideo: summary.video != nil, count: summary.count ?? 1)
        case .youTubeOther:
            throw PythonEngine.Failure(message: String(localized: "YouTube playlists and channels can't be downloaded yet. Share a single video."))
        case .invalid:
            throw PythonEngine.Failure(message: String(localized: "There is no link in this text."))
        }
    }

    // MARK: Queue

    /// Downloads the card's link.
    func download(_ mode: LinkMode) {
        guard let preview else { return }
        var job = LinkJob(id: UUID().uuidString, url: preview.url, engine: preview.engine, videoID: preview.videoID, mode: mode,
                          quality: mode == .video ? quality : .best, title: preview.title)
        job.uploader = preview.uploader
        job.site = preview.site
        job.thumbnail = preview.thumbnail
        job.duration = preview.duration
        add(job)
        clearPreview()
    }

    /// Downloads a link without a card first (shared from another app).
    func enqueue(text: String, mode: LinkMode, quality: LinkQuality, id: String = UUID().uuidString) {
        let job: LinkJob
        switch linkRoute(text: text) {
        case .youTube(let videoID, let url):
            job = LinkJob(id: id, url: url, engine: .youtube, videoID: videoID, mode: mode, quality: mode == .video ? quality : .best, title: "")
        case .site(let url, let host):
            var found = LinkJob(id: id, url: url, engine: .ytdlp, videoID: nil, mode: mode, quality: mode == .video ? quality : .best, title: "")
            found.site = host
            job = found
        case .youTubeOther, .invalid:
            link = text
            read(text)
            return
        }
        add(job)
    }

    private func add(_ job: LinkJob) {
        jobs.insert(job, at: 0)
        save()
        askForNotifications()
        runNext()
    }

    func cancel(_ id: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        if runningID == id {
            stopEngine(for: jobs[index])
            jobs[index].state = .cancelled
        } else if jobs[index].isActive {
            jobs[index].state = .cancelled
            removeWork(id)
        }
        save()
    }

    func retry(_ id: String) {
        guard let index = jobs.firstIndex(where: { $0.id == id }), !jobs[index].isActive || jobs[index].state == .paused else { return }
        jobs[index].state = .queued
        jobs[index].error = nil
        jobs[index].resumeOnReturn = false
        save()
        runNext()
    }

    /// Removes a download from the list, its file with it.
    func delete(_ id: String) {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        if job.isActive { cancel(id) }
        if let url = fileURL(job) { try? FileManager.default.removeItem(at: url) }
        removeWork(id)
        jobs.removeAll { $0.id == id }
        save()
    }

    func clearFinished() {
        jobs.removeAll { !$0.isActive }
        save()
    }

    private func runNext() {
        guard runningID == nil, !samples, !suspended, let next = jobs.lastIndex(where: { $0.state == .queued }) else {
            if runningID == nil { endBackgroundTime() }
            return
        }
        let id = jobs[next].id
        runningID = id
        jobs[next].state = .running
        jobs[next].error = nil
        jobs[next].step = nil
        lastSample = nil
        beginBackgroundTime()
        runTask = Task { await run(id) }
    }

    private func update(_ id: String, _ change: (inout LinkJob) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        change(&jobs[index])
    }

    private func job(_ id: String) -> LinkJob? { jobs.first { $0.id == id } }

    private func run(_ id: String) async {
        guard let start = job(id) else { return }
        let work = Self.workFolder.appendingPathComponent(id, isDirectory: true)
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: work.appendingPathComponent("cancel"))
        do {
            let result: URL
            switch start.engine {
            case .youtube: result = try await runYouTube(start, work: work)
            case .ytdlp: result = try await runYtDlp(start, work: work)
            }
            guard job(id)?.state == .running else { throw PythonEngine.Cancelled() }
            let saved = try place(result, title: job(id)?.title ?? start.title)
            removeWork(id)
            update(id) {
                $0.state = .finished
                $0.file = saved.lastPathComponent
                $0.size = (try? FileManager.default.attributesOfItem(atPath: saved.path)[.size] as? UInt64) ?? 0
                $0.fraction = 1
                $0.step = nil
                $0.speed = 0
                $0.eta = nil
                $0.finished = Date()
            }
            if let done = job(id) { notifyIfAway(done) }
        } catch {
            let current = job(id)?.state
            update(id) {
                $0.step = nil
                $0.speed = 0
                $0.eta = nil
                // Paused or cancelled meanwhile, or already waiting again ("Try Again" right after "Cancel").
                guard current == .running else { return }
                if error is PythonEngine.Cancelled || (error as? CoreError) == .Cancelled {
                    $0.state = .cancelled
                } else {
                    $0.state = .failed
                    $0.error = Self.words(for: error)
                }
            }
            if job(id)?.state == .cancelled { removeWork(id) }
        }
        runningID = nil
        runTask = nil
        save()
        runNext()
    }

    // MARK: Engines

    private func runYouTube(_ start: LinkJob, work: URL) async throws -> URL {
        guard let videoID = start.videoID else { throw PythonEngine.Failure(message: String(localized: "There is no link in this text.")) }
        if start.title.isEmpty, let info = try? await mediaInfo(videoId: videoID) {
            update(start.id) {
                $0.title = info.title
                $0.uploader = info.uploader
                $0.site = "YouTube"
                $0.thumbnail = info.thumbnailUrl
                $0.duration = info.durationSeconds.map { Double($0) }
            }
        }
        let files = try await mediaDownload(job: start.id, videoId: videoID, audioOnly: start.mode == .audio,
                                            maxHeight: UInt32(start.quality.rawValue), folder: work.path)
        update(start.id) { $0.height = Int(files.height) }
        if start.mode == .audio, let audio = files.audioPath { return URL(fileURLWithPath: audio) }
        guard let video = files.videoPath else { throw PythonEngine.Failure(message: String(localized: "Could not download this video")) }
        if files.muxed { return URL(fileURLWithPath: video) }
        guard let audio = files.audioPath else { return URL(fileURLWithPath: video) }
        update(start.id) { $0.step = String(localized: "Joining picture and sound") }
        return try await MediaJoiner.join(video: URL(fileURLWithPath: video), audio: URL(fileURLWithPath: audio),
                                          output: work.appendingPathComponent("joined.mp4"), durationMs: files.durationMs)
    }

    private func runYtDlp(_ start: LinkJob, work: URL) async throws -> URL {
        if start.title.isEmpty {
            update(start.id) { $0.step = String(localized: "Reading the link") }
            if let data = try? await PythonEngine.call("probe", ["url": start.url]),
               let summary = try? JSONDecoder().decode(PythonSummary.self, from: data) {
                update(start.id) {
                    $0.title = summary.title
                    $0.uploader = summary.uploader
                    if !summary.site.isEmpty { $0.site = summary.site }
                    $0.thumbnail = summary.thumbnail
                    $0.duration = summary.duration
                }
            }
            update(start.id) { $0.step = nil }
        }
        let progressFile = work.appendingPathComponent("progress.jsonl")
        try? FileManager.default.removeItem(at: progressFile)
        FileManager.default.createFile(atPath: progressFile.path, contents: nil)
        var argument: [String: Any] = [
            "job": start.id, "url": start.url, "mode": start.mode.rawValue, "dir": work.path,
            "progress": progressFile.path, "cancel": work.appendingPathComponent("cancel").path,
        ]
        if start.mode == .video, start.quality != .best { argument["height"] = start.quality.rawValue }
        let reader = Task { await follow(progressFile, job: start.id) }
        defer { reader.cancel() }
        let data = try await PythonEngine.call("download", argument)
        let summary = try JSONDecoder().decode(PythonSummary.self, from: data)
        update(start.id) {
            if !summary.title.isEmpty { $0.title = summary.title }
            if $0.uploader.isEmpty { $0.uploader = summary.uploader }
            if $0.thumbnail.isEmpty { $0.thumbnail = summary.thumbnail }
            $0.height = summary.plan?.height ?? 0
            $0.keptAsIs = summary.plan?.compatible == false
        }
        let files = (summary.files ?? []).map { URL(fileURLWithPath: $0) }
        guard let first = files.first, let plan = summary.plan else { throw PythonEngine.Failure(message: String(localized: "The download did not finish.")) }
        switch plan.kind {
        case "pair" where files.count >= 2:
            update(start.id) { $0.step = String(localized: "Joining picture and sound") }
            return try await MediaJoiner.join(video: files[0], audio: files[1], output: work.appendingPathComponent("joined.mp4"),
                                              durationMs: summary.duration.map { UInt64($0 * 1000) })
        case "extract":
            update(start.id) { $0.step = String(localized: "Taking out the sound") }
            return try await MediaJoiner.extractSound(from: first, to: work.appendingPathComponent("sound.m4a"))
        default:
            return first
        }
    }

    /// Reads the progress lines yt-dlp writes until the download ends.
    private func follow(_ file: URL, job id: String) async {
        var offset: UInt64 = 0
        var rest = Data()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            try? handle.seek(toOffset: offset)
            let data = handle.readDataToEndOfFile()
            try? handle.close()
            guard !data.isEmpty else { continue }
            offset += UInt64(data.count)
            rest.append(data)
            var last: PythonProgress?
            while let newline = rest.firstIndex(of: 0x0A) {
                let line = rest[rest.startIndex..<newline]
                rest.removeSubrange(rest.startIndex...newline)
                if let progress = try? JSONDecoder().decode(PythonProgress.self, from: line) { last = progress }
            }
            guard let last, last.status == "downloading" else { continue }
            let parts = Double(max(1, last.parts ?? 1))
            let part = Double(last.part ?? 0)
            let total = last.total ?? 0
            let downloaded = last.downloaded ?? 0
            let within = total > 0 ? min(1, downloaded / total) : 0
            update(id) {
                guard $0.state == .running else { return }
                $0.fraction = (part + within) / parts
                $0.received = UInt64(max(0, downloaded))
                $0.total = UInt64(max(0, total))
                $0.speed = last.speed ?? 0
                $0.eta = last.eta
            }
        }
    }

    /// Progress of a YouTube download, from the core's thread.
    fileprivate func coreProgress(job id: String, received: UInt64, total: UInt64) {
        guard runningID == id else { return }
        let now = Date()
        var speed = job(id)?.speed ?? 0
        if let sample = lastSample, received > sample.bytes {
            let seconds = now.timeIntervalSince(sample.time)
            if seconds >= 0.5 {
                let current = Double(received - sample.bytes) / seconds
                speed = speed > 0 ? speed * 0.7 + current * 0.3 : current
                lastSample = (now, received)
            }
        } else if lastSample == nil || received < (lastSample?.bytes ?? 0) {
            lastSample = (now, received)
        }
        update(id) {
            guard $0.state == .running else { return }
            $0.received = received
            $0.total = total
            $0.fraction = total > 0 ? min(1, Double(received) / Double(total)) : 0
            $0.speed = speed
            $0.eta = speed > 0 && total > received ? Double(total - received) / speed : nil
        }
    }

    private func stopEngine(for job: LinkJob) {
        switch job.engine {
        case .youtube: mediaCancel(job: job.id)
        case .ytdlp:
            let marker = Self.workFolder.appendingPathComponent(job.id, isDirectory: true).appendingPathComponent("cancel")
            FileManager.default.createFile(atPath: marker.path, contents: Data())
        }
    }

    private func removeWork(_ id: String) {
        try? FileManager.default.removeItem(at: Self.workFolder.appendingPathComponent(id, isDirectory: true))
    }

    /// Moves the finished file to Documents/Deviload under the video's title.
    private func place(_ file: URL, title: String) throws -> URL {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let ext = file.pathExtension.isEmpty ? "mp4" : file.pathExtension.lowercased()
        let base = Self.fileName(for: title)
        var target = Self.folder.appendingPathComponent("\(base).\(ext)")
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = Self.folder.appendingPathComponent("\(base) (\(number)).\(ext)")
            number += 1
        }
        try FileManager.default.moveItem(at: file, to: target)
        return target
    }

    /// A file name from a title: no path or reserved characters, at most 80 characters.
    static func fileName(for title: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let cleaned = title.unicodeScalars.map { banned.contains($0) ? " " : String($0) }.joined()
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let short = String(cleaned.prefix(80)).trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? "Download" : short
    }

    static func words(for error: Error) -> String {
        if let core = error as? CoreError { return Core.message(for: core) }
        if error is PythonEngine.Cancelled { return String(localized: "Cancelled") }
        return error.localizedDescription
    }

    // MARK: Background time and the app coming back

    private func beginBackgroundTime() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Deviload download") { [weak self] in
            Task { @MainActor in self?.backgroundTimeEnded() }
        }
    }

    private func endBackgroundTime() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    /// iOS is about to suspend the app: the download stops cleanly and continues when the app is back.
    private func backgroundTimeEnded() {
        suspended = true
        if let id = runningID, let current = job(id) {
            update(id) {
                $0.state = .paused
                $0.resumeOnReturn = true
                $0.speed = 0
                $0.eta = nil
            }
            stopEngine(for: current)
            save()
        }
        endBackgroundTime()
    }

    func appBecameActive() {
        suspended = false
        collectShared()
        checkClipboard()
        var resumed = false
        // One that is still stopping waits in the queue until it has stopped.
        for index in jobs.indices where jobs[index].state == .paused && jobs[index].resumeOnReturn {
            jobs[index].state = .queued
            jobs[index].resumeOnReturn = false
            resumed = true
        }
        if resumed { save() }
        runNext()
    }

    // MARK: Clipboard

    /// Offers the clipboard's link without reading it: iOS shows no paste prompt for this.
    func checkClipboard() {
        let board = UIPasteboard.general
        guard board.changeCount != clipboardChange, !samples else { return }
        clipboardChange = board.changeCount
        if board.hasURLs {
            clipboardOffer = true
            return
        }
        guard board.hasStrings else {
            clipboardOffer = false
            return
        }
        board.detectPatterns(for: [UIPasteboard.DetectionPattern.probableWebURL]) { result in
            let found = (try? result.get())?.contains(UIPasteboard.DetectionPattern.probableWebURL) == true
            Task { @MainActor in LinkDownloads.shared.clipboardOffer = found }
        }
    }

    // MARK: Notifications

    private func askForNotifications() {
        guard !ScreenshotMode.isActive else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notifyIfAway(_ job: LinkJob) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Download finished")
        content.body = job.title.isEmpty ? (job.file ?? "") : job.title
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "deviload-\(job.id)", content: content, trigger: nil))
    }

    // MARK: yt-dlp updates

    func loadVersions() {
        guard versions == nil, PythonEngine.isBundled else { return }
        Task { versions = try? await PythonEngine.versions() }
    }

    func updateYtDlp() {
        guard !updating else { return }
        if jobs.contains(where: { $0.engine == .ytdlp && $0.state == .running }) {
            updateMessage = String(localized: "Wait until the current download finishes.")
            return
        }
        updating = true
        updateMessage = nil
        Task {
            defer { updating = false }
            do {
                let current = try? await PythonEngine.versions()
                let installed = try await YtDlpUpdater.install(skipping: current?.version)
                if let installed {
                    versions = try await PythonEngine.versions()
                    updateMessage = String(localized: "yt-dlp \(installed) is installed.")
                } else {
                    updateMessage = String(localized: "yt-dlp is up to date.")
                }
            } catch {
                updateMessage = Self.words(for: error)
            }
        }
    }

    // MARK: Saving the list

    private func load() {
        guard let data = try? Data(contentsOf: stateFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        jobs = (try? decoder.decode([LinkJob].self, from: data)) ?? []
    }

    private func save() {
        guard !samples else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(jobs) else { return }
        try? data.write(to: stateFile, options: .atomic)
    }

    // MARK: Screenshots

    /// Made-up downloads for the CI screenshot (no network): one running, finished ones, a failure, and a card.
    func showSamples() {
        samples = true
        let now = Date()
        func sample(_ title: String, _ site: String, _ uploader: String, _ mode: LinkMode, _ state: LinkJob.State) -> LinkJob {
            var job = LinkJob(id: UUID().uuidString, url: "https://example.com", engine: site == "YouTube" ? .youtube : .ytdlp, videoID: nil,
                              mode: mode, quality: .best, title: title)
            job.site = site
            job.uploader = uploader
            job.state = state
            job.created = now
            return job
        }
        var running = sample("NASA\u{2019}s Vantage Point to View Earth", "nasa.gov", "NASA Goddard", .video, .running)
        running.thumbnail = "https://images-assets.nasa.gov/video/GSFC_20170419_EarthFleet_m12586_2017/GSFC_20170419_EarthFleet_m12586_2017~medium.jpg"
        running.fraction = 0.62
        running.received = 41_200_000
        running.total = 66_500_000
        running.speed = 3_400_000
        running.eta = 8
        var queued = sample("The Weeknd - Blinding Lights (Official Audio)", "YouTube", "The Weeknd", .audio, .queued)
        queued.thumbnail = "https://yt3.googleusercontent.com/R_cjQK3wwLPEzri1jerx-79zgzGocoKvwGU3NMONaTsaMM0Idd641pfB8r5jgfpn6I8JAoFtf9RBIcI=w544-h544-l90-rj"
        queued.created = now
        var video = sample("Perseverance Rover\u{2019}s Descent and Touchdown on Mars (Official NASA Video)", "YouTube", "NASA", .video, .finished)
        video.thumbnail = "https://i.ytimg.com/vi/4czjS9h4Fpg/hqdefault.jpg"
        video.height = 1080
        video.size = 54_200_000
        video.file = "Perseverance Rover\u{2019}s Descent and Touchdown on Mars.mp4"
        var audio = sample("Daft Punk - Get Lucky (Official Audio)", "YouTube", "Daft Punk", .audio, .finished)
        audio.thumbnail = "https://yt3.googleusercontent.com/N55arCGj69gtw6thXK8JUPisxoVYiwuIEQ7I6SGlkEyNcSJ7xIWPe76Vuu1SiUqRyx5w9qvR_zV8fV3CWQ=w544-h544-l90-rj"
        audio.size = 6_100_000
        audio.file = "Daft Punk - Get Lucky (Official Audio).m4a"
        var failed = sample("Private video", "X", "", .video, .failed)
        failed.error = String(localized: "This video is private or was removed.")
        jobs = [running, queued, video, audio, failed]
        link = "https://www.youtube.com/watch?v=4czjS9h4Fpg"
        preview = LinkPreview(url: link, engine: .ytdlp, videoID: nil, title: "Perseverance Rover\u{2019}s Descent and Touchdown on Mars (Official NASA Video)", uploader: "NASA",
                              site: "YouTube", duration: nil, thumbnail: "https://i.ytimg.com/vi/4czjS9h4Fpg/hqdefault.jpg", heights: [1080, 720, 480], videoCompatible: true,
                              audioCompatible: true, hasVideo: true, count: 1)
        clipboardOffer = true
    }

    /// A real download for a CI screenshot (`-screenshot engine` / `ytvideo`): the link and mode given.
    func screenshotDownload(_ text: String, mode: LinkMode, quality: LinkQuality) {
        samples = false
        enqueue(text: text, mode: mode, quality: quality)
    }
}

/// The core's progress callbacks, on its download thread, handed to the main actor.
final class MediaProgressBridge: MediaObserver, @unchecked Sendable {
    func progress(job: String, received: UInt64, total: UInt64) {
        Task { @MainActor in LinkDownloads.shared.coreProgress(job: job, received: received, total: total) }
    }
}
