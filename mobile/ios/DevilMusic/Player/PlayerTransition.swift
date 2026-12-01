import SwiftUI

/// The mini player's cover grows into the full player (iOS 18's zoom transition, which also lets a swipe down
/// close it); before iOS 18 the full player is a sheet.
private struct PlayerNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    var playerNamespace: Namespace.ID? {
        get { self[PlayerNamespaceKey.self] }
        set { self[PlayerNamespaceKey.self] = newValue }
    }
}

private let nowPlayingID = "now-playing"

private struct PlayerTransitionSource: ViewModifier {
    @Environment(\.playerNamespace) private var namespace

    func body(content: Content) -> some View {
        if let namespace {
            if #available(iOS 18.0, *) {
                content.matchedTransitionSource(id: nowPlayingID, in: namespace)
            } else {
                content
            }
        } else {
            content
        }
    }
}

struct FullPlayerPresentation<Player: View>: ViewModifier {
    @Binding var isPresented: Bool
    let namespace: Namespace.ID
    let player: () -> Player

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.fullScreenCover(isPresented: $isPresented) {
                player().navigationTransition(.zoom(sourceID: nowPlayingID, in: namespace))
            }
        } else {
            content.sheet(isPresented: $isPresented) { player() }
        }
    }
}

extension View {
    /// Marks the mini player's cover as where the full player grows from.
    func playerTransitionSource() -> some View { modifier(PlayerTransitionSource()) }

    func fullPlayer<Player: View>(isPresented: Binding<Bool>, namespace: Namespace.ID, @ViewBuilder player: @escaping () -> Player) -> some View {
        modifier(FullPlayerPresentation(isPresented: isPresented, namespace: namespace, player: player))
    }
}
