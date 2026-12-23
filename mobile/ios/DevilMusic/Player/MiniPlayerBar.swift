import SwiftUI

/// The small player above the tab bar: in the system's tab bar accessory on iOS 26, a floating frosted bar before.
/// Tapping it opens the full player.
struct MiniPlayerBar: View {
    enum Style { case accessory, floating }
    static let floatingHeight: CGFloat = 64

    var style: Style
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: player.current?.artworkUrl ?? "", size: style == .accessory ? 32 : 44, cornerRadius: style == .accessory ? 6 : 12)
                .playerTransitionSource()
            VStack(alignment: .leading, spacing: 1) {
                MarqueeText(text: player.current?.title ?? String(localized: "Not Playing"), font: .subheadline.weight(.semibold))
                if let song = player.current {
                    MarqueeText(text: subtitle(for: song), font: .caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            Button { player.togglePlay() } label: {
                // A circle means play, here as everywhere.
                Group {
                    if player.isStarting {
                        ProgressView().tint(Color.page)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                }
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Color.page)
                .frame(width: 40, height: 40)
                .background(Color.ink, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .disabled(player.current == nil)
            .accessibilityLabel(player.isPlaying || player.isStarting ? Text("Pause") : Text("Play"))
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
        }
        .foregroundStyle(.primary)
        .padding(.leading, style == .accessory ? 14 : 10)
        .padding(.trailing, style == .accessory ? 14 : 4)
        .frame(height: style == .accessory ? nil : Self.floatingHeight)
        .background(alignment: .bottom) {
            if style == .floating { MiniProgress(clock: player.clock) }
        }
        .contentShape(Rectangle())
        .onTapGesture { if player.current != nil { player.showFullPlayer = true } }
        .modifier(FloatingShape(active: style == .floating))
        .contextMenu {
            if let song = player.current { SongMenu(item: song) }
        }
    }

    private func subtitle(for song: MediaItem) -> String {
        if case .failed(let message) = player.phase { return message }
        return song.artistLine
    }

}

/// The thin progress line under the floating mini player; it alone follows the clock.
private struct MiniProgress: View {
    @ObservedObject var clock: PlaybackClock

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(Color.devil)
                .frame(width: geometry.size.width * clock.fraction, height: 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 1)
        .allowsHitTesting(false)
    }
}

private struct FloatingShape: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.floatingSurface(cornerRadius: 22)
        } else {
            content
        }
    }
}
