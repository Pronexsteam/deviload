import SwiftUI

/// Home, Search and Library tabs with the mini player above the tab bar, and the full player as a sheet.
struct RootView: View {
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        tabsWithMiniPlayer
            .sheet(isPresented: $player.showFullPlayer) {
                FullPlayerView()
                    .environmentObject(player)
            }
            .task { await Core.warmUp() }
            .task { await ScreenshotDriver.run(router: router, player: player) }
    }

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
