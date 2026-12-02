import SwiftUI

/// Home, Search, Library and Downloads tabs with the mini player above the tab bar; the full player, settings, sign-in and
/// "Add to Playlist" as sheets; one alert for what the library or a download could not do.
struct RootView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var player: PlayerModel
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var downloads: DownloadCenter
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var playerSpace

    var body: some View {
        tabsWithMiniPlayer
            .environment(\.playerNamespace, playerSpace)
            .environment(\.pickPlaylist, { router.addToPlaylist = SongBatch(items: $0) })
            .fullPlayer(isPresented: $player.showFullPlayer, namespace: playerSpace) {
                FullPlayerView().withStores(player: player, library: library, downloads: downloads, router: router)
            }
            .background {
                // Separate hosts, so two kinds of sheet never compete for the same view.
                Color.clear
                    .sheet(isPresented: $router.showSettings) {
                        SettingsView().withStores(player: player, library: library, downloads: downloads, router: router)
                    }
                Color.clear
                    .sheet(item: $router.signIn) { service in
                        SignInView(service: service).withStores(player: player, library: library, downloads: downloads, router: router)
                    }
                Color.clear
                    .sheet(item: $router.syncLink) { code in
                        DesktopSyncView(initialLink: code.link).withStores(player: player, library: library, downloads: downloads, router: router)
                    }
                Color.clear
                    .sheet(item: $router.addToPlaylist) { batch in
                        AddToPlaylistSheet(items: batch.items).withStores(player: player, library: library, downloads: downloads, router: router)
                    }
            }
            .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { library.message = nil; downloads.message = nil } })) {
                Button("OK", role: .cancel) {}
            }
            .banner(text: library.banner) { library.banner = nil }
            .task { await Core.warmUp() }
            .task { await ScreenshotDriver.run(router: router, player: player, library: library, downloads: downloads) }
            // Links shared to Deviload while the app was away, a link on the clipboard, paused downloads.
            .onChange(of: scenePhase) { phase in
                if phase == .active { LinkDownloads.shared.appBecameActive() }
            }
    }

    private var problem: String? { library.message ?? downloads.message }

    private var tabs: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppTab.home)
            SearchView()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppTab.search)
            LibraryView()
                .tabItem { Label("Library", systemImage: "square.stack.fill") }
                .tag(AppTab.library)
            LinkDownloadsView()
                .tabItem { Label("Downloads", systemImage: "arrow.down.circle.fill") }
                .tag(AppTab.downloads)
        }
    }

    @ViewBuilder
    private var tabsWithMiniPlayer: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            // The system places the accessory above the floating tab bar and shrinks it when the bar minimizes.
            tabs
                .tabViewBottomAccessory { MiniPlayerBar(style: .accessory) }
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            floating
        }
        #else
        floating
        #endif
    }

    /// Before iOS 26: a frosted bar floating just above the tab bar (49 points tall on every iPhone).
    private var floating: some View {
        tabs.overlay(alignment: .bottom) {
            if player.current != nil {
                MiniPlayerBar(style: .floating)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 49 + 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: player.current != nil)
    }
}

extension View {
    /// Sheets get the app's stores explicitly.
    func withStores(player: PlayerModel, library: LibraryStore, downloads: DownloadCenter, router: Router) -> some View {
        environmentObject(player)
            .environmentObject(library)
            .environmentObject(downloads)
            .environmentObject(router)
    }
}
