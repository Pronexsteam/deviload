import AVFoundation
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Looks, as Prism has them: how the full player and the lyrics are drawn. A font, a background (the cover's
/// colours moving, the cover blurred, a solid colour, or the song's Canvas), a layout (a large cover, or a compact
/// one with the lyrics under it), and the lyrics' size and alignment. Looks can be saved by name, shared as a small
/// JSON file and imported from one.
struct PlayerLook: Codable, Hashable, Identifiable {
    enum FontChoice: String, Codable, CaseIterable { case standard, rounded, serif, mono }
    enum Background: String, Codable, CaseIterable { case ambient, blurredCover, solid, canvas }
    enum Layout: String, Codable, CaseIterable { case large, compact }
    enum Alignment: String, Codable, CaseIterable { case leading, center }

    var id: String { name }
    var name: String
    var font: FontChoice = .standard
    var background: Background = .ambient
    var layout: Layout = .large
    /// The lyrics' size, 0.8 to 1.4 of the standard.
    var lyricScale: Double = 1
    var lyricAlignment: Alignment = .leading

    static let standard = PlayerLook(name: "Devil Music")
    static let presets: [PlayerLook] = [
        standard,
        PlayerLook(name: "Clean", font: .rounded, background: .solid, layout: .large, lyricScale: 1, lyricAlignment: .leading),
        PlayerLook(name: "Cinema", font: .standard, background: .canvas, layout: .large, lyricScale: 1.1, lyricAlignment: .leading),
        PlayerLook(name: "Karaoke", font: .rounded, background: .blurredCover, layout: .compact, lyricScale: 1.25, lyricAlignment: .center),
        PlayerLook(name: "Liner Notes", font: .serif, background: .blurredCover, layout: .large, lyricScale: 0.9, lyricAlignment: .leading),
    ]

    var design: Font.Design {
        switch font {
        case .standard: return .default
        case .rounded: return .rounded
        case .serif: return .serif
        case .mono: return .monospaced
        }
    }

    var textAlignment: TextAlignment { lyricAlignment == .center ? .center : .leading }
    var frameAlignment: SwiftUI.Alignment { lyricAlignment == .center ? .center : .leading }

    /// The shared file: a format name and version around the look.
    private struct Document: Codable {
        var format = "devil-music-look"
        var version = 1
        var look: PlayerLook
    }

    func exported() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(Document(look: self))).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
    }

    /// A look from a shared file; unknown values fall back, sizes are kept in range.
    static func imported(_ data: Data) -> PlayerLook? {
        guard let document = try? JSONDecoder().decode(Document.self, from: data), document.format == "devil-music-look" else { return nil }
        var look = document.look
        look.name = String(look.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if look.name.isEmpty { look.name = String(localized: "Imported Look") }
        look.lyricScale = min(1.4, max(0.8, look.lyricScale.isFinite ? look.lyricScale : 1))
        return look
    }
}

@MainActor
final class LookStore: ObservableObject {
    static let shared = LookStore()

    @Published var current: PlayerLook { didSet { save() } }
    @Published private(set) var saved: [PlayerLook] { didSet { save() } }

    private let defaults = UserDefaults.standard

    private init() {
        let decoder = JSONDecoder()
        current = defaults.data(forKey: "look.current").flatMap { try? decoder.decode(PlayerLook.self, from: $0) } ?? .standard
        saved = defaults.data(forKey: "look.saved").flatMap { try? decoder.decode([PlayerLook].self, from: $0) } ?? []
    }

    func keep(as name: String) {
        var look = current
        look.name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        guard !look.name.isEmpty else { return }
        saved.removeAll { $0.name == look.name }
        saved.insert(look, at: 0)
        current = look
    }

    func add(_ look: PlayerLook) {
        saved.removeAll { $0.name == look.name }
        saved.insert(look, at: 0)
        current = look
    }

    func remove(_ look: PlayerLook) { saved.removeAll { $0.name == look.name } }

    private func save() {
        let encoder = JSONEncoder()
        defaults.set(try? encoder.encode(current), forKey: "look.current")
        defaults.set(try? encoder.encode(saved), forKey: "look.saved")
    }
}

extension View {
    /// The look's font design (iOS 16.1; the standard font before it).
    @ViewBuilder
    func lookFont(_ look: PlayerLook) -> some View {
        if #available(iOS 16.1, *) { self.fontDesign(look.design) } else { self }
    }
}

/// The full player's background as the look asks: the cover's colours, the cover blurred, a solid colour from the
/// cover, or the Canvas (the colours until it is ready).
struct LookBackground: View {
    let look: PlayerLook
    @ObservedObject var canvas: CanvasPlayer
    let palette: [UIColor]
    let artwork: UIImage?
    var dim: Double

    var body: some View {
        switch look.background {
        case .ambient:
            AmbientBackground(palette: palette, dim: dim)
        case .blurredCover:
            ZStack {
                Color.black
                if let artwork {
                    Image(uiImage: artwork).resizable().scaledToFill().blur(radius: 60).opacity(0.85)
                }
                Color.black.opacity(dim + 0.15)
            }
            .ignoresSafeArea()
        case .solid:
            Color(uiColor: (palette.last ?? .darkGray).playerBackground(darker: true)).ignoresSafeArea()
        case .canvas:
            ZStack {
                AmbientBackground(palette: palette, dim: dim)
                if canvas.ready {
                    VideoLayerView(player: canvas.player)
                        .ignoresSafeArea()
                        .transition(.opacity)
                    LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
                }
            }
            .animation(.easeInOut(duration: 0.6), value: canvas.ready)
        }
    }
}

/// The song's Canvas: a short muted video looping from its local file (the core downloads it once). Played only
/// while the full player is on screen with the app in front, and only for a look that shows it.
@MainActor
final class CanvasPlayer: ObservableObject {
    @Published private(set) var ready = false
    let player = AVQueuePlayer()
    private var looper: AVPlayerLooper?
    private var songID: String?
    private var visible = false
    private var task: Task<Void, Never>?
    private var watcher: AnyCancellable?

    init() {
        player.isMuted = true
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        player.audiovisualBackgroundPlaybackPolicy = .pauses
        watcher = player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                Task { @MainActor [weak self] in if status == .playing, self?.looper != nil { self?.ready = true } }
            }
    }

    /// The song changed or the look did: finds the new song's Canvas when the look shows it.
    func update(for song: MediaItem?, look: PlayerLook) {
        guard look.background == .canvas, let song, song.kind == .song else { clear(); return }
        guard song.id != songID else { return }
        clear()
        songID = song.id
        task = Task { [weak self] in
            let found: String? = try? await canvasFile(title: song.title, artist: song.artists.first ?? song.artistLine, album: song.albumName)
            guard let self, !Task.isCancelled, self.songID == song.id, let path = found else { return }
            let item = AVPlayerItem(url: URL(fileURLWithPath: path))
            self.looper = AVPlayerLooper(player: self.player, templateItem: item)
            if self.visible { self.player.play() }
            Diagnostics.note("Canvas shown for \u{201C}\(song.title)\u{201D}")
        }
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible, looper != nil { player.play() } else { player.pause() }
    }

    private func clear() {
        task?.cancel()
        looper?.disableLooping()
        looper = nil
        player.pause()
        player.removeAllItems()
        songID = nil
        ready = false
    }
}

/// Choosing, editing, saving, sharing and importing looks.
struct LooksSheet: View {
    @ObservedObject private var store = LookStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var name = ""
    @State private var importing = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(PlayerLook.presets + store.saved) { look in
                                    Button { store.current = look } label: {
                                        // Preset names are translated; saved looks keep the name they were given.
                                        Text(LocalizedStringKey(look.name))
                                            .font(.subheadline.weight(.semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(store.current == look ? Color.ink : Color.plate, in: Capsule())
                                            .foregroundStyle(store.current == look ? Color.page : Color.primary)
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        if store.saved.contains(look) {
                                            Button(role: .destructive) { store.remove(look) } label: { Label("Delete", systemImage: "trash") }
                                        }
                                    }
                                }
                            }
                        }
                    } header: {
                        Text("Looks")
                    }
                    Section {
                        Picker("Font", selection: $store.current.font) {
                            Text("Standard").tag(PlayerLook.FontChoice.standard)
                            Text("Rounded").tag(PlayerLook.FontChoice.rounded)
                            Text("Serif").tag(PlayerLook.FontChoice.serif)
                            Text("Monospaced").tag(PlayerLook.FontChoice.mono)
                        }
                        Picker("Background", selection: $store.current.background) {
                            Text("Cover Colours").tag(PlayerLook.Background.ambient)
                            Text("Blurred Cover").tag(PlayerLook.Background.blurredCover)
                            Text("Solid").tag(PlayerLook.Background.solid)
                            Text("Canvas").tag(PlayerLook.Background.canvas)
                        }
                        Picker("Layout", selection: $store.current.layout) {
                            Text("Large Cover").tag(PlayerLook.Layout.large)
                            Text("Compact with Lyrics").tag(PlayerLook.Layout.compact)
                        }
                    } footer: {
                        Text("Canvas shows a short looping video for songs that have one, from the community Canvas collection.")
                    }
                    Section {
                        VStack(alignment: .leading) {
                            Text("Lyrics Size")
                            Slider(value: $store.current.lyricScale, in: 0.8...1.4, step: 0.05)
                        }
                        Picker("Lyrics Alignment", selection: $store.current.lyricAlignment) {
                            Text("Left").tag(PlayerLook.Alignment.leading)
                            Text("Centre").tag(PlayerLook.Alignment.center)
                        }
                        .pickerStyle(.segmented)
                    } header: {
                        Text("Lyrics")
                    }
                    Section {
                        Button { name = store.current.name; naming = true } label: { Label("Save Look", systemImage: "square.and.arrow.down") }
                        ShareLink(item: store.current.exported(), preview: SharePreview(Text(verbatim: store.current.name))) {
                            Label("Share Look", systemImage: "square.and.arrow.up")
                        }
                        Button { importing = true } label: { Label("Import Look", systemImage: "doc.badge.plus") }
                    }
                }
                .listRowBackground(Color.plate)
            }
            .devilPage()
            .navigationTitle(Text("Looks"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Save Look", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Save") { store.keep(as: name) }
                Button("Cancel", role: .cancel) {}
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let look = PlayerLook.imported(data) {
                    store.add(look)
                } else {
                    problem = String(localized: "This file is not a Devil Music look.")
                }
            }
            .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
    }
}
