import SwiftUI

/// A playlist's cover as desktop Devil Music makes it (`src/music-playlist-art.js`): the covers of its first songs
/// in a 2 × 2 collage (one cover fills it, two share it side by side, three put the third across the bottom), and
/// with no covers the playlist's first letter on the desktop's dark rose gradient.
struct PlaylistArtwork: View {
    let items: [MediaItem]
    let name: String
    var size: CGFloat
    var cornerRadius: CGFloat = 8

    private var covers: [String] {
        var seen = Set<String>()
        var found: [String] = []
        for item in items where !item.artworkUrl.isEmpty && !seen.contains(item.artworkUrl) {
            seen.insert(item.artworkUrl)
            found.append(item.artworkUrl)
            if found.count == 4 { break }
        }
        return found
    }

    var body: some View {
        let covers = covers
        let half = size / 2
        ZStack {
            RadialGradient(colors: [Color(hex: 0x6A374B), Color(hex: 0x201D29)], center: UnitPoint(x: 0.2, y: 0.1), startRadius: 0, endRadius: size * 1.1)
            switch covers.count {
            case 0:
                Text(verbatim: name.first.map { String($0).uppercased() } ?? "")
                    .font(.system(size: size * 0.42, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.88))
            case 1:
                cell(covers[0], width: size, height: size)
            case 2:
                HStack(spacing: 0) {
                    cell(covers[0], width: half, height: size)
                    cell(covers[1], width: half, height: size)
                }
            case 3:
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        cell(covers[0], width: half, height: half)
                        cell(covers[1], width: half, height: half)
                    }
                    cell(covers[2], width: size, height: half)
                }
            default:
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        cell(covers[0], width: half, height: half)
                        cell(covers[1], width: half, height: half)
                    }
                    HStack(spacing: 0) {
                        cell(covers[2], width: half, height: half)
                        cell(covers[3], width: half, height: half)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .accessibilityHidden(true)
    }

    /// One cover filling its part of the square.
    private func cell(_ url: String, width: CGFloat, height: CGFloat) -> some View {
        ArtworkView(url: url, size: max(width, height), cornerRadius: 0)
            .frame(width: width, height: height)
            .clipped()
    }
}
