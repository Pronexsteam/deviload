import SwiftUI

/// The small player above the tab bar: in the system's tab bar accessory on iOS 26, a floating frosted bar before.
/// Tapping it opens the full player.
struct MiniPlayerBar: View {
    enum Style { case accessory, floating }
    static let floatingHeight: CGFloat = 60

    var style: Style
    @EnvironmentObject private var player: PlayerModel

    var body: some View {
        HStack(spacing: 12) {
            ArtworkView(url: player.current?.artworkUrl ?? "", size: style == .accessory ? 32 : 42, cornerRadius: style == .accessory ? 6 : 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(player.current?.title ?? String(localized: "Not Playing"))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let song = player.current {
                    Text(subtitle(for: song))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Button { player.togglePlay() } label: {
                Group {
                    if player.phase == .loading {
                        ProgressView()
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    }
                }
                .font(.title3)
                .frame(width: 36, height: 36)
                .contentShape(Rectangle())
            }
            .disabled(player.current == nil)
            .accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play"))
            Button { player.next() } label: {
                Image(systemName: "forward.fill")
                    .font(.title3)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .disabled(!player.hasNext)
            .accessibilityLabel(Text("Next"))
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, style == .accessory ? 14 : 10)
        .frame(height: style == .accessory ? nil : Self.floatingHeight)
        .background(alignment: .bottom) {
            if style == .floating { progress }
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

    private var progress: some View {
        GeometryReader { geometry in
            let fraction = player.duration > 0 ? min(1, player.elapsed / player.duration) : 0
            Capsule()
                .fill(Color.devil)
                .frame(width: geometry.size.width * fraction, height: 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 1)
        .allowsHitTesting(false)
    }
}

private struct FloatingShape: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        if active {
            content.floatingSurface(cornerRadius: 16)
        } else {
            content
        }
    }
}
