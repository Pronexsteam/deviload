import SwiftUI

/// The playing song's position and length. Kept out of PlayerModel so that the four ticks a second redraw only the
/// views that show time (progress bars, the lyrics), not menus, rows or pages.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var elapsed: Double = 0 { didSet { stamped = Date() } }
    @Published var duration: Double = 0
    /// How fast the position moves now (the speed while playing, 0 while paused); not published.
    var rate: Double = 0
    private var stamped = Date()

    var fraction: Double { duration > 0 ? min(1, max(0, elapsed / duration)) : 0 }

    /// The position between two ticks, for animations drawn every frame (karaoke): the last tick moved on by the
    /// time since, at most half a second.
    func position(at date: Date) -> Double {
        elapsed + min(0.5, max(0, date.timeIntervalSince(stamped))) * rate
    }
}
