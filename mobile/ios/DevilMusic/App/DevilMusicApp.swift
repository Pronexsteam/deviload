import SwiftUI

@main
struct DevilMusicApp: App {
    @StateObject private var player: PlayerModel
    @StateObject private var router = Router()
    @StateObject private var library: LibraryStore
    @StateObject private var downloads: DownloadCenter

    init() {
        // The core first: the views ask it for the home feed and the library as soon as they appear.
        Core.launch()
        let library = LibraryStore()
        let downloads = DownloadCenter()
        let player = PlayerModel()
        library.load()
        downloads.begin()
        player.attach(library: library, downloads: downloads)
        _library = StateObject(wrappedValue: library)
        _downloads = StateObject(wrappedValue: downloads)
        _player = StateObject(wrappedValue: player)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .withStores(player: player, library: library, downloads: downloads, router: router)
                .tint(Color.devil)
                .onAppear { NowPlayingBridge.shared.endLeftoverActivities() }
                .onOpenURL { url in
                    guard url.scheme == "devilmusic" else { return }
                    if url.host == "sync" { router.syncLink = SyncLink(link: url.absoluteString) }
                    // The widget opens the player.
                    if url.host == "player", player.current != nil { player.showFullPlayer = true }
                }
        }
    }
}
