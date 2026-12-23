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
        LinkDownloads.shared.begin()
        player.attach(library: library, downloads: downloads)
        _library = StateObject(wrappedValue: library)
        _downloads = StateObject(wrappedValue: downloads)
        _player = StateObject(wrappedValue: player)
        // A chosen tab is a lighter tone, not a colour.
        UITabBar.appearance().tintColor = .label
        UITabBar.appearance().unselectedItemTintColor = .secondaryLabel
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .withStores(player: player, library: library, downloads: downloads, router: router)
                .tint(Color.ink)
                .onAppear { NowPlayingBridge.shared.endLeftoverActivities() }
                .onOpenURL { url in
                    guard url.scheme == "devilmusic" else { return }
                    if url.host == "sync" { router.syncLink = SyncLink(link: url.absoluteString) }
                    // Share → Deviload in another app (the share extension).
                    if url.host == "download", let shared = SharedLinkQueue.link(from: url) {
                        router.tab = .downloads
                        LinkDownloads.shared.accept(shared)
                    }
                    // The widget opens the player.
                    if url.host == "player", player.current != nil { player.showFullPlayer = true }
                }
        }
    }
}
