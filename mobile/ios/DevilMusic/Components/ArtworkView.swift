import SwiftUI

/// A cover from the core's address, sized for the screen (the best address that loads), with a quiet placeholder
/// while it loads.
struct ArtworkView: View {
    let url: String
    var size: CGFloat
    var cornerRadius: CGFloat = 8
    var circle = false

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    private var candidates: [URL] { Core.artCandidates(url, points: size, scale: scale) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: circle ? size / 2 : cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color(uiColor: .secondarySystemFill))
            Image(systemName: circle ? "person.fill" : "music.note")
                .font(.system(size: size * 0.32, weight: .medium))
                .foregroundStyle(.tertiary)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .task(id: candidates.first) {
            let candidates = candidates
            guard !candidates.isEmpty else { image = nil; return }
            if let hit = ImagePipeline.shared.cached(candidates, maxPixels: size * scale) { image = hit; return }
            image = nil
            let loaded = await ImagePipeline.shared.image(candidates, maxPixels: size * scale)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
        .accessibilityHidden(true)
    }
}
