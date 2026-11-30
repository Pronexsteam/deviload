import SwiftUI

extension View {
    /// The floating-control surface: Liquid Glass on iOS 26, the system's frosted material before it.
    @ViewBuilder
    func floatingSurface(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            materialSurface(cornerRadius: cornerRadius)
        }
        #else
        materialSurface(cornerRadius: cornerRadius)
        #endif
    }

    private func materialSurface(cornerRadius: CGFloat) -> some View {
        background(.regularMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }

    /// Room at the bottom of a scrolling page for the floating mini player (before iOS 26, where it is an overlay).
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
}

private struct MiniPlayerInset: ViewModifier {
    @EnvironmentObject private var player: PlayerModel

    func body(content: Content) -> some View {
        if usesTabAccessory {
            content
        } else {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: player.current == nil ? 0 : MiniPlayerBar.floatingHeight + 12)
            }
        }
    }
}

/// Whether the mini player lives in the system tab bar accessory (iOS 26) instead of a custom overlay.
var usesTabAccessory: Bool {
    #if compiler(>=6.2)
    if #available(iOS 26.0, *) { return true }
    #endif
    return false
}
