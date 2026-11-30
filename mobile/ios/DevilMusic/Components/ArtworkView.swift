import SwiftUI

/// A cover from the core's address, sized for the screen, with a quiet placeholder while it loads.
struct ArtworkView: View {
    let url: String
    var size: CGFloat
    var cornerRadius: CGFloat = 8
    var circle = false

    @Environment(\.displayScale) private var scale
    @State private var image: UIImage?

    private var address: URL? { Core.art(url, points: size, scale: scale) }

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
        .task(id: address) {
            guard let address else { image = nil; return }
            if let hit = ImagePipeline.shared.cached(address) { image = hit; return }
            image = nil
            let loaded = await ImagePipeline.shared.image(address)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { image = loaded }
        }
        .accessibilityHidden(true)
    }
}
