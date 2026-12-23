import SwiftUI
#if canImport(ShazamKit)
import ShazamKit
#endif

/// "What's playing?": listens for a few seconds with ShazamKit (iOS 17's managed session, which handles the
/// microphone itself) and opens the song it names in Search. For iOS 17 and later.
///
/// ShazamKit's catalog needs the ShazamKit service on the App ID that signs the app. A sideloaded build is signed
/// with the listener's own team, whose App ID usually lacks it: then ShazamKit answers with an error. So no screen
/// opens this one now; it waits for a build signed with that service.
@available(iOS 17.0, *)
struct RecognizeView: View {
    @EnvironmentObject private var router: Router
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recognizer = Recognizer()

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()
                ZStack {
                    Circle().fill(Color.devil.opacity(recognizer.state == .listening ? 0.22 : 0.12)).frame(width: 180, height: 180)
                        .animation(.easeInOut(duration: 0.3), value: recognizer.state)
                    Image(systemName: "waveform").font(.system(size: 64, weight: .semibold)).foregroundStyle(Color.devil)
                }
                status
                Spacer()
                if recognizer.state != .listening {
                    Button { Task { await recognizer.listen() } } label: { Label("Listen Again", systemImage: "mic.fill") }
                        .buttonStyle(DevilGlassButtonStyle(prominent: true))
                }
            }
            .padding(24)
            .devilPage()
            .navigationTitle(Text("What's Playing?"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { recognizer.stop(); dismiss() } } }
            .task { await recognizer.listen() }
            .onDisappear { recognizer.stop() }
        }
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private var status: some View {
        switch recognizer.state {
        case .idle, .listening:
            Text("Listening\u{2026}").font(.title3.weight(.semibold))
        case .found(let title, let artist):
            VStack(spacing: 6) {
                Text(verbatim: title).font(.title2.weight(.bold)).multilineTextAlignment(.center)
                Text(verbatim: artist).font(.title3).foregroundStyle(.secondary)
                Button {
                    let query = "\(title) \(artist)"
                    router.tab = .search
                    router.searchText = query
                    router.submittedQuery = query
                    dismiss()
                } label: { Label("Find in Devil Music", systemImage: "magnifyingglass") }
                    .buttonStyle(DevilGlassButtonStyle())
                    .padding(.top, 12)
            }
        case .noMatch:
            Text("No song recognized. Try closer to the music.").font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
        case .failed(let message):
            Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}

@available(iOS 17.0, *)
@MainActor
final class Recognizer: ObservableObject {
    enum State: Equatable { case idle, listening, found(String, String), noMatch, failed(String) }
    @Published private(set) var state: State = .idle
    private let session = SHManagedSession()

    func listen() async {
        state = .listening
        switch await session.result() {
        case .match(let match):
            let item = match.mediaItems.first
            state = .found(item?.title ?? "", item?.artist ?? "")
        case .noMatch:
            state = .noMatch
        case .error(let error, _):
            Diagnostics.note("Song recognition failed: \(error.localizedDescription)")
            state = .failed(String(localized: "Recognition is not available in this build: \(error.localizedDescription)"))
        @unknown default:
            state = .noMatch
        }
    }

    func stop() {
        session.cancel()
        if state == .listening { state = .idle }
    }
}
