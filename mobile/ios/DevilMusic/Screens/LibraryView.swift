import SwiftUI

/// The library comes in the next phase (liked songs, playlists, saved songs); this tab says so.
struct LibraryView: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        NavigationStack(path: $router.libraryPath) {
            VStack(spacing: 14) {
                Image(systemName: "music.note.house")
                    .font(.system(size: 52, weight: .light))
                    .foregroundStyle(Color.devil)
                Text("Your library will live here")
                    .font(.title3.weight(.semibold))
                Text("Liked songs, playlists and songs saved on this iPhone are coming next.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .miniPlayerInset()
            .navigationTitle("Library")
            .navigationDestination(for: Destination.self) { DetailView(destination: $0) }
        }
    }
}
