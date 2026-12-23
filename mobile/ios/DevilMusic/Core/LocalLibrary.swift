import AVFoundation
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

/// Your own music files on this iPhone (Library, On this iPhone): FLAC, ALAC, WAV, AIFF, MP3 and M4A picked in the
/// Files app are copied into the app (Application Support/DevilMusic/local), their tags and embedded cover read
/// with AVFoundation, and played as they are, without conversion (AVFoundation decodes FLAC on iOS 11 and later).
/// A file's id is "local:" and the SHA-256 of its bytes, as desktop Devil Music names local files, so these songs
/// can join playlists and travel in the library profile. The files themselves never leave the phone.
@MainActor
final class LocalLibrary: ObservableObject {
    static let shared = LocalLibrary()

    struct Song: Codable, Hashable, Identifiable {
        let id: String
        var file: String
        var title: String
        var artists: [String]
        var album: String?
        var duration: Double?
        var cover: String?
        var added: Date

        var item: MediaItem {
            MediaItem(id: id, kind: .song, title: title, subtitle: artists.joined(separator: ", "), artists: artists, artworkUrl: "",
                      durationSeconds: duration.map { UInt32(max(0, $0.rounded())) }, videoId: nil)
        }
    }

    /// Kinds the picker offers.
    static let types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff, UTType("org.xiph.flac") ?? .audio, UTType(filenameExtension: "flac") ?? .audio]

    @Published private(set) var songs: [Song] = []
    @Published private(set) var importing = 0
    @Published var message: String?

    private let folder: URL = Core.dataFolder.appendingPathComponent("local", isDirectory: true)
    private var index: URL { folder.appendingPathComponent("index.json") }

    private init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Lossless files are large and are copies: they stay out of iCloud backups, like the downloaded songs.
        var place = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? place.setResourceValues(values)
        if let data = try? Data(contentsOf: index), let saved = try? JSONDecoder().decode([Song].self, from: data) {
            songs = saved.filter { FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.file).path) }
        }
    }

    func fileURL(for id: String) -> URL? {
        songs.first { $0.id == id }.map { folder.appendingPathComponent($0.file) }
    }

    func coverURL(for id: String) -> URL? {
        songs.first { $0.id == id }?.cover.map { folder.appendingPathComponent($0) }
    }

    func song(_ id: String) -> Song? { songs.first { $0.id == id } }

    /// Copies the picked files in and reads their tags; a file already here is not copied twice.
    func importFiles(_ urls: [URL]) async {
        importing += urls.count
        defer { importing = 0 }
        var failed = 0
        for url in urls {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let song = try await copyIn(url)
                if !songs.contains(where: { $0.id == song.id }) { songs.insert(song, at: 0) }
            } catch {
                failed += 1
                Diagnostics.note("Local file not added: \(error.localizedDescription)")
            }
            importing = max(0, importing - 1)
        }
        save()
        if failed > 0 { message = String(localized: "Some files could not be added.") }
    }

    func delete(_ id: String) {
        guard let song = song(id) else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(song.file))
        if let cover = song.cover { try? FileManager.default.removeItem(at: folder.appendingPathComponent(cover)) }
        songs.removeAll { $0.id == id }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(songs) else { return }
        try? data.write(to: index, options: .atomic)
    }

    private func copyIn(_ source: URL) async throws -> Song {
        let folder = folder
        // Hash and copy away from the main thread: lossless files are large.
        let (hash, name) = try await Task.detached(priority: .userInitiated) { () throws -> (String, String) in
            let handle = try FileHandle(forReadingFrom: source)
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
            let hash = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            let ext = source.pathExtension.lowercased()
            let name = "\(hash).\(ext.isEmpty ? "audio" : ext)"
            let target = folder.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: source, to: target) }
            return (hash, name)
        }.value
        let target = folder.appendingPathComponent(name)
        let asset = AVURLAsset(url: target)
        let metadata = (try? await asset.load(.commonMetadata)) ?? []
        let duration = (try? await asset.load(.duration)).map(\.seconds).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        func text(_ key: AVMetadataKey) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: metadata, withKey: key, keySpace: .common).first else { return nil }
            let value: String? = try? await item.load(.stringValue)
            return value.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        let title = await text(.commonKeyTitle) ?? source.deletingPathExtension().lastPathComponent
        let artist = await text(.commonKeyArtist)
        let album = await text(.commonKeyAlbumName)
        var cover: String?
        if let art = AVMetadataItem.metadataItems(from: metadata, withKey: AVMetadataKey.commonKeyArtwork, keySpace: .common).first,
           let data = try? await art.load(.dataValue), let image = UIImage(data: data) {
            let name = "\(hash).jpg"
            if let jpeg = image.jpegData(compressionQuality: 0.85) {
                try? jpeg.write(to: folder.appendingPathComponent(name), options: .atomic)
                cover = name
            }
        }
        guard (try? await asset.load(.isPlayable)) == true else {
            try? FileManager.default.removeItem(at: target)
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        return Song(id: "local:\(hash)", file: name, title: title, artists: artist.map { [$0] } ?? [], album: album, duration: duration, cover: cover, added: Date())
    }
}

/// Library, On this iPhone: your own files, with Add Files, play, add to a playlist, delete.
struct LocalFilesView: View {
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var local = LocalLibrary.shared
    @State private var picking = false

    var body: some View {
        List {
            // The rows of a grouped list are our plates, not the system's grey.
            Group {
                Section {
                    Button { picking = true } label: { Label("Add Files", systemImage: "plus") }
                        .foregroundStyle(Color.devil)
                    if local.importing > 0 {
                        HStack { ProgressView(); Text("Adding files\u{2026}").foregroundStyle(.secondary) }
                    }
                } footer: {
                    Text("FLAC, ALAC, WAV, AIFF, MP3 and M4A from the Files app. They are copied into Devil Music, play without loss and never leave this iPhone.")
                }
                if !local.songs.isEmpty {
                    Section {
                        ForEach(local.songs) { song in
                            Button { player.play(local.songs.map(\.item), startAt: song.item) } label: {
                                HStack(spacing: 12) {
                                    LocalCover(id: song.id, size: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(verbatim: song.title).lineLimit(1)
                                        Text(verbatim: [song.artists.joined(separator: ", "), song.album ?? ""].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(verbatim: (song.file as NSString).pathExtension.uppercased())
                                        .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                                }
                            }
                            .foregroundStyle(.primary)
                            .contextMenu { SongMenu(item: song.item) }
                        }
                        .onDelete { offsets in offsets.map { local.songs[$0].id }.forEach { local.delete($0) } }
                    }
                }
            }
            .listRowBackground(Color.plate)
        }
        .listStyle(.insetGrouped)
        .miniPlayerInset()
        .devilPage()
        .navigationTitle(Text("On This iPhone"))
        .fileImporter(isPresented: $picking, allowedContentTypes: LocalLibrary.types, allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { await local.importFiles(urls) }
        }
        .alert(local.message ?? "", isPresented: Binding(get: { local.message != nil }, set: { if !$0 { local.message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// A local song's embedded cover, or a note.
struct LocalCover: View {
    let id: String
    var size: CGFloat

    var body: some View {
        Group {
            if let url = LocalLibrary.shared.coverURL(for: id), let image = UIImage(contentsOfFile: url.path) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                ZStack {
                    Color(uiColor: .secondarySystemFill)
                    Image(systemName: "waveform").foregroundStyle(.tertiary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}
