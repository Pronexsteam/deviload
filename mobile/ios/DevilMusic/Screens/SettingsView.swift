import SwiftUI
import UniformTypeIdentifiers

/// Settings (the gear on Home and Library): accounts, the library file, playback cache, about.
struct SettingsView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @Environment(\.dismiss) private var dismiss

    @State private var signingIn: AccountService?
    @State private var syncing = false
    @State private var importing = false
    @State private var importText: String?
    @State private var exporting = false
    @State private var exportDocument = ProfileDocument(text: "")
    @State private var notice: String?
    @State private var cacheCleared = false
    @State private var liveActivity = NowPlayingBridge.liveActivityEnabled

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    account(.youTube, signedIn: library.accounts.youtube)
                    account(.spotify, signedIn: library.accounts.spotify)
                } header: {
                    Text("Accounts")
                } footer: {
                    Text("Sign in to see your own YouTube Music home and to bring your liked songs and playlists into the library. The sign-in stays on this iPhone.")
                }

                Section {
                    Button { syncing = true } label: { Label("Sync with Computer", systemImage: "qrcode.viewfinder") }
                    Button { importing = true } label: { Label("Import Desktop Library", systemImage: "square.and.arrow.down") }
                    Button {
                        if let text = library.exportProfile() {
                            exportDocument = ProfileDocument(text: text)
                            exporting = true
                        }
                    } label: { Label("Export Library", systemImage: "square.and.arrow.up") }
                } header: {
                    Text("Library")
                } footer: {
                    Text("Moves liked songs, playlists and saved albums to and from Devil Music on the computer (Settings, Music profile).")
                }

                Section {
                    HStack {
                        Text("Downloaded songs")
                        Spacer()
                        Text(verbatim: "\(downloads.saved.count) \u{00B7} \(byteCount(downloads.totalBytes))").foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            await clearAudioCache()
                            URLCache.shared.removeAllCachedResponses()
                            cacheCleared = true
                        }
                    } label: {
                        HStack {
                            Text("Clear Playback Cache")
                            Spacer()
                            if cacheCleared { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                        }
                    }
                    Button(role: .destructive) { library.clearRecent() } label: { Text("Clear Recently Played") }
                    Button(role: .destructive) { try? clearListeningStats() } label: { Text("Clear Listening Stats") }
                } header: {
                    Text("Playback")
                }

                Section {
                    Toggle("Live Activity", isOn: $liveActivity)
                        .onChange(of: liveActivity) { on in
                            NowPlayingBridge.liveActivityEnabled = on
                            if !on { NowPlayingBridge.shared.endActivity() }
                        }
                } footer: {
                    Text("The song playing on the Lock Screen and in the Dynamic Island. The home-screen widget needs an App Group, which some sideloading tools do not grant; it then asks you to open Devil Music.")
                }

                Section {
                    HStack { Text("Version"); Spacer(); Text(verbatim: appVersion).foregroundStyle(.secondary) }
                    HStack { Text("Music core"); Spacer(); Text(verbatim: coreVersion()).foregroundStyle(.secondary) }
                    Link(destination: URL(string: "https://github.com/Pronexsteam/deviload")!) {
                        Label("Deviload on GitHub", systemImage: "link")
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text("Devil Music plays YouTube Music. When YouTube asks to slow down, the app waits instead of trying again.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .background {
                Color.clear.sheet(isPresented: $syncing) { DesktopSyncView().environmentObject(library) }
            }
            .sheet(item: $signingIn, onDismiss: { library.refreshAccounts() }) { service in
                SignInView(service: service)
                    .environmentObject(library)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText, .data]) { result in
                guard case .success(let url) = result else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                    importText = text
                } else {
                    notice = String(localized: "Could not read this file.")
                }
            }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "devil-music-profile") { _ in }
            .confirmationDialog("Import this library?", isPresented: Binding(get: { importText != nil }, set: { if !$0 { importText = nil } }), titleVisibility: .visible) {
                Button("Add to My Library") { runImport(replace: false) }
                Button("Replace My Library", role: .destructive) { runImport(replace: true) }
                Button("Cancel", role: .cancel) { importText = nil }
            } message: {
                Text("Adding keeps what is here and brings the liked songs, playlists and albums of the file.")
            }
            .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .banner(text: library.banner) { library.banner = nil }
            .onAppear { library.refreshAccounts() }
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func runImport(replace: Bool) {
        guard let text = importText else { return }
        importText = nil
        if let summary = library.importProfile(text, replace: replace) {
            notice = String(localized: "Imported: \(Int(summary.liked)) liked songs, \(Int(summary.playlists)) playlists, \(Int(summary.collections)) albums and artists.")
        }
    }

    @ViewBuilder
    private func account(_ service: AccountService, signedIn: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: service == .youTube ? "play.rectangle.fill" : "dot.radiowaves.left.and.right")
                    .foregroundStyle(service == .youTube ? Color.red : Color.green)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: service.displayName).font(.body.weight(.semibold))
                    (signedIn ? Text("Signed in") : Text("Not signed in")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if library.syncing == service { ProgressView() }
            }
            HStack(spacing: 10) {
                if signedIn {
                    Button {
                        Task { await library.sync(service) }
                    } label: { Text("Sync Library") }
                    .buttonStyle(.bordered)
                    .disabled(library.syncing != nil)
                    Button(role: .destructive) { library.signOutOf(service) } label: { Text("Sign Out") }
                        .buttonStyle(.bordered)
                } else {
                    Button { signingIn = service } label: { Text("Sign In") }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.devil)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// The library file for the Files app: the desktop music profile JSON.
struct ProfileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
