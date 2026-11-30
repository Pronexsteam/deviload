import SwiftUI

@main
struct DevilMusicApp: App {
    @StateObject private var player: PlayerModel
    @StateObject private var router = Router()

    init() {
        // The core first: the views ask it for the home feed as soon as they appear.
        Core.launch()
        _player = StateObject(wrappedValue: PlayerModel())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(router)
                .tint(Color.devil)
        }
    }
}
