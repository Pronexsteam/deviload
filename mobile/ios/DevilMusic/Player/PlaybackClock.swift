import SwiftUI

/// The playing song's position and length. Kept out of PlayerModel so that the four ticks a second redraw only the
/// views that show time (progress bars, the lyrics), not menus, rows or pages.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0

    var fraction: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }
}
