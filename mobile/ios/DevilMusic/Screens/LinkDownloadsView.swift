import AVKit
import Photos
import SwiftUI

/// The Downloads tab (Deviload on the phone): a link field, the card of the pasted link with Video and Audio, and
/// the downloads with their progress. Finished files are in the Files app under Devil Music, folder Deviload.
struct LinkDownloadsView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var player: PlayerModel
    @ObservedObject private var store = LinkDownloads.shared
    @FocusState private var fieldFocused: Bool
    @State private var playing: URL?

    var body: some View {
        NavigationStack {
            List {
                // The rows of a grouped list are our plates, not the system's grey.
                Group {
                    // An empty page says first what this is, and the field under it is the one thing to do.
                    if store.jobs.isEmpty && store.preview == nil {
                        Section {
                            VStack(spacing: 10) {
                                SignPlate(symbol: "link", side: 64)
                                Text("Your downloads appear here").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                                Text("They are saved in the Files app, On My iPhone, Devil Music, Deviload.")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 28)
                            .padding(.bottom, 4)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                    Section {
                        linkField
                            .padding(.vertical, 4)
                        if store.probing {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text("Reading the link\u{2026}").foregroundStyle(.secondary)
                            }
                        }
                        if let problem = store.probeError {
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .font(.subheadline)
                                .foregroundStyle(.orange)
                        }
                    } footer: {
                        if store.preview == nil && !store.probing {
                            Text("TikTok, Instagram, YouTube, VK, X, SoundCloud and many more. In another app you can also tap Share and choose Deviload.")
                        }
                    }

                    if let preview = store.preview {
                        Section {
                            LinkPreviewCard(preview: preview)
                                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                            if preview.hasVideo {
                                Picker(selection: $store.quality) {
                                    ForEach(LinkQuality.allCases) { quality in
                                        Text(verbatim: quality.label).tag(quality)
                                    }
                                } label: {
                                    Text("Quality")
                                }
                                .pickerStyle(.segmented)
                            }
                            HStack(spacing: 12) {
                                Button { store.download(.video) } label: {
                                    Label("Video file", systemImage: "film").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(DevilKey(main: true))
                                .disabled(!preview.hasVideo)
                                Button { store.download(.audio) } label: {
                                    Label("Audio", systemImage: "music.note").frame(maxWidth: .infinity)
                                }
                                .buttonStyle(DevilKey())
                            }
                            .listRowSeparator(.hidden)
                        } footer: {
                            VStack(alignment: .leading, spacing: 4) {
                                if preview.hasVideo && !preview.videoCompatible {
                                    Text("This site only offers video formats an iPhone can't play or join; the file is saved as it is.")
                                }
                                if !preview.audioCompatible {
                                    Text("The sound is saved in the site's own format, which an iPhone may not play.")
                                }
                                if preview.count > 1 {
                                    Text("This post has \(preview.count) videos; the first one is downloaded.")
                                }
                            }
                        }
                    }

                    if !store.jobs.isEmpty {
                        Section {
                            ForEach(store.jobs) { job in
                                LinkJobRow(job: job, play: { playing = $0 })
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) { store.delete(job.id) } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        } header: {
                            HStack {
                                Text("Downloads")
                                Spacer()
                                if store.jobs.contains(where: { !$0.isActive }) {
                                    Button("Clear") { store.clearFinished() }
                                        .font(.subheadline)
                                        .textCase(nil)
                                }
                            }
                        } footer: {
                            // Which yt-dlp does the work, once the app's Python has answered.
                            if let versions = store.versions {
                                Text(verbatim: "yt-dlp \(versions.version) \u{00B7} Python \(versions.python)")
                            }
                        }
                    }
                }
                .listRowBackground(Color.plate)
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.immediately)
            .miniPlayerInset()
            .devilPageLit()
            .navigationTitle("Downloads")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { router.showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(Text("Settings"))
                }
            }
        }
        .overlay(alignment: .top) {
            if store.clipboardOffer && store.preview == nil && !store.probing {
                ClipboardOffer()
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: store.clipboardOffer)
        .banner(text: store.banner) { store.banner = nil }
        .sheet(item: Binding(get: { playing.map(PlayingFile.init) }, set: { playing = $0?.url })) { file in
            LinkPlayerSheet(url: file.url)
                .onAppear { if player.isPlaying || player.isStarting { player.pause() } }
        }
        .background {
            // Its own host, so it never competes with the player sheet.
            Color.clear.sheet(isPresented: $store.shareSample) {
                ShareCard(title: "Perseverance Rover\u{2019}s Descent and Touchdown on Mars (Official NASA Video)", link: "https://www.youtube.com/watch?v=4czjS9h4Fpg", stage: .choose)
                    .presentationDetents([.height(340)])
                    .presentationDragIndicator(.hidden)
            }
        }
        .onAppear {
            store.checkClipboard()
            store.loadVersions()
        }
    }

    private var linkField: some View {
        HStack(spacing: 8) {
            Image(systemName: "link").foregroundStyle(.secondary)
            TextField("Paste a link", text: $store.link)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.go)
                .focused($fieldFocused)
                .onSubmit { store.read(store.link) }
            if !store.link.isEmpty {
                Button { store.clearPreview() } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
            }
            // A system paste button: iOS asks nothing when the listener taps it.
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                Task { @MainActor in
                    fieldFocused = false
                    store.read(text)
                }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(.capsule)
            .tint(Color.devil)
        }
    }
}

private struct PlayingFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

/// "A link is on the clipboard": offered when the app comes to the front with a web address copied.
private struct ClipboardOffer: View {
    @ObservedObject private var store = LinkDownloads.shared

    var body: some View {
        HStack(spacing: 12) {
            SignPlate(symbol: "doc.on.clipboard")
            VStack(alignment: .leading, spacing: 2) {
                Text("Download this?").font(.subheadline.weight(.semibold))
                Text("A link is on the clipboard.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                Task { @MainActor in
                    store.clipboardOffer = false
                    store.read(text)
                }
            }
            .buttonBorderShape(.capsule)
            .tint(Color.devil)
            Button { store.clipboardOffer = false } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .floatingSurface(cornerRadius: 22)
    }
}

/// The pasted link: its picture, title, author, site and length.
struct LinkPreviewCard: View {
    let preview: LinkPreview

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LinkThumbnail(url: preview.thumbnail, symbol: preview.hasVideo ? "play.fill" : "waveform")
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay(alignment: .bottomTrailing) {
                    if let duration = preview.duration, duration > 0 {
                        Text(verbatim: timeText(duration))
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(.black.opacity(0.65), in: Capsule())
                            .foregroundStyle(.white)
                            .padding(8)
                    }
                }
            Text(verbatim: preview.title.isEmpty ? preview.url : preview.title)
                .font(.headline)
                .lineLimit(2)
            Text(verbatim: [preview.uploader, preview.site].filter { !$0.isEmpty }.joined(separator: " \u{00B7} "))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// A web picture, or a gradient with a symbol while there is none.
struct LinkThumbnail: View {
    let url: String
    var symbol = "play.fill"
    var cornerRadius: CGFloat = 12

    var body: some View {
        ZStack {
            // Until the picture comes: a quiet plate with the sign of what it is.
            Color.plate
            Image(systemName: symbol)
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.secondary)
            if let address = URL(string: url), url.hasPrefix("https://") {
                AsyncImage(url: address) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// One download: progress while it runs, what went wrong, or the finished file with its actions.
struct LinkJobRow: View {
    let job: LinkJob
    let play: (URL) -> Void
    @ObservedObject private var store = LinkDownloads.shared

    private var file: URL? { store.fileURL(job) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // A finished file is clear and carries a tick; one on its way is dimmed, so the two are told apart at a glance.
            LinkThumbnail(url: job.thumbnail, symbol: job.mode == .video ? "film" : "music.note", cornerRadius: 8)
                .frame(width: 64, height: 44)
                .opacity(job.state == .finished ? 1 : 0.45)
                .overlay(alignment: .bottomTrailing) {
                    if job.state == .finished {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .heavy))
                            .foregroundStyle(Color.page)
                            .frame(width: 18, height: 18)
                            .background(Color.ink, in: Circle())
                            .offset(x: 5, y: 5)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: job.title.isEmpty ? job.url : job.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                status
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if job.state == .finished, let file { play(file) }
        }
    }

    private var kind: String {
        job.mode == .video ? String(localized: "Video file") : String(localized: "Audio")
    }

    @ViewBuilder
    private var status: some View {
        switch job.state {
        case .running:
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: job.fraction)
                    .tint(Color.devil)
                Text(verbatim: runningLine)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        case .queued:
            Text(verbatim: "\(kind) \u{00B7} \(job.site) \u{00B7} \(String(localized: "Waiting"))").font(.caption).foregroundStyle(.secondary)
        case .paused:
            Text("Paused: continues when Devil Music is open").font(.caption).foregroundStyle(.secondary)
        case .failed:
            Text(verbatim: job.error ?? String(localized: "Could not download")).font(.caption).foregroundStyle(.red).lineLimit(3)
        case .cancelled:
            Text("Cancelled").font(.caption).foregroundStyle(.secondary)
        case .finished:
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: finishedLine).font(.caption).foregroundStyle(.secondary)
                if job.keptAsIs {
                    Text("Saved in the site's format; an iPhone may not play it.").font(.caption2).foregroundStyle(.orange)
                }
                if file == nil && job.file != nil && !ScreenshotMode.isActive {
                    Text("The file was removed in the Files app.").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
    }

    private var runningLine: String {
        if let step = job.step { return step }
        var parts = ["\(Int((job.fraction * 100).rounded()))%"]
        if job.speed > 0 { parts.append("\(byteCount(UInt64(job.speed)))/s") }
        if let eta = job.eta, eta.isFinite, eta >= 0 { parts.append(String(localized: "\(timeText(eta)) left")) }
        return parts.joined(separator: " \u{00B7} ")
    }

    private var finishedLine: String {
        var parts = [kind]
        if job.mode == .video && job.height > 0 { parts.append("\(job.height)p") }
        if let name = job.file, !(name as NSString).pathExtension.isEmpty { parts.append((name as NSString).pathExtension.uppercased()) }
        if job.size > 0 { parts.append(byteCount(job.size)) }
        if !job.site.isEmpty { parts.append(job.site) }
        return parts.joined(separator: " \u{00B7} ")
    }

    @ViewBuilder
    private var trailing: some View {
        switch job.state {
        case .running, .queued, .paused:
            Button { store.cancel(job.id) } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Cancel Download"))
        case .failed, .cancelled:
            Button { store.retry(job.id) } label: {
                Image(systemName: "arrow.clockwise.circle.fill").font(.title2).foregroundStyle(Color.ink)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Try Again"))
        case .finished:
            Menu {
                if let file {
                    Button { play(file) } label: { Label("Play", systemImage: "play.fill") }
                    ShareLink(item: file) { Label("Share", systemImage: "square.and.arrow.up") }
                    Button { showInFiles(file) } label: { Label("Show in Files", systemImage: "folder") }
                    if job.mode == .video {
                        Button { saveToPhotos(file) } label: { Label("Save to Photos", systemImage: "photo.on.rectangle") }
                    } else {
                        Button { addToLibrary(file) } label: { Label("Add to Devil Music Library", systemImage: "plus.square.on.square") }
                    }
                }
                Button(role: .destructive) { store.delete(job.id) } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title2).foregroundStyle(Color.ink)
            }
            .accessibilityLabel(Text("More"))
        }
    }

    private func showInFiles(_ file: URL) {
        let path = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
        if let url = URL(string: "shareddocuments://\(path)") { UIApplication.shared.open(url) }
    }

    private func saveToPhotos(_ file: URL) {
        guard UIVideoAtPathIsCompatibleWithSavedPhotosAlbum(file.path) else {
            store.banner = String(localized: "Photos can't take this video format.")
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor in LinkDownloads.shared.banner = String(localized: "Allow Devil Music to add to Photos in Settings.") }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: file)
            }) { saved, _ in
                Task { @MainActor in
                    LinkDownloads.shared.banner = saved ? String(localized: "Saved to Photos") : String(localized: "Could not save to Photos.")
                }
            }
        }
    }

    private func addToLibrary(_ file: URL) {
        Task {
            await LocalLibrary.shared.importFiles([file])
            if LocalLibrary.shared.message == nil { store.banner = String(localized: "Added to On This iPhone") }
        }
    }
}

/// A finished download played in the app.
struct LinkPlayerSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    Color.black
                }
            }
            .background(Color.black)
            .navigationTitle(Text(verbatim: url.deletingPathExtension().lastPathComponent))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .onAppear {
            let created = AVPlayer(url: url)
            player = created
            created.play()
        }
        .onDisappear { player?.pause() }
    }
}

/// Settings, Downloader: which yt-dlp the app uses, and Update yt-dlp.
struct DownloaderSettingsSection: View {
    @ObservedObject private var store = LinkDownloads.shared

    var body: some View {
        Section {
            HStack {
                Text(verbatim: "yt-dlp")
                Spacer()
                if let versions = store.versions {
                    Text(verbatim: versions.updated ? "\(versions.version) \u{00B7} \(String(localized: "updated"))" : versions.version)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: "\u{2013}").foregroundStyle(.secondary)
                }
            }
            if let versions = store.versions {
                HStack { Text(verbatim: "Python"); Spacer(); Text(verbatim: versions.python).foregroundStyle(.secondary) }
            }
            Button { store.updateYtDlp() } label: {
                HStack {
                    Text("Update yt-dlp")
                    Spacer()
                    if store.updating { ProgressView() }
                }
            }
            .disabled(store.updating)
            if let message = store.updateMessage {
                Text(verbatim: message).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Downloader")
        } footer: {
            Text("Sites change often; a newer yt-dlp from GitHub keeps them working. YouTube links use Devil Music's own engine.")
        }
        .onAppear { store.loadVersions() }
    }
}
