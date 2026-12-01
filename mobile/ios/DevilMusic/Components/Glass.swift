import SwiftUI

extension View {
    /// The floating-control surface: Liquid Glass on iOS 26; before it, the app's own liquid glass (frosted
    /// material, a specular rim brighter at the top, a soft highlight and a slow sheen), all drawn by the GPU.
    @ViewBuilder
    func floatingSurface(cornerRadius: CGFloat) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            modifier(LiquidGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        }
        #else
        modifier(LiquidGlass(shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)))
        #endif
    }

    /// The same surface in a capsule (buttons).
    @ViewBuilder
    func capsuleGlass(tint: Color? = nil) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            self.glassEffect(tint.map { Glass.regular.tint($0).interactive() } ?? .regular.interactive(), in: Capsule())
        } else {
            modifier(LiquidGlass(shape: Capsule(), tint: tint))
        }
        #else
        modifier(LiquidGlass(shape: Capsule(), tint: tint))
        #endif
    }

    /// Room at the bottom of a scrolling page for the floating mini player (before iOS 26, where it is an overlay).
    func miniPlayerInset() -> some View { modifier(MiniPlayerInset()) }
}

/// Glass before iOS 26: material blur, a tint, a rim of light, a highlight across the top and a sheen that drifts
/// across now and then. The sheen is one animated gradient offset, so it costs no layout per frame.
struct LiquidGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    var tint: Color?
    @Environment(\.colorScheme) private var scheme
    @State private var sheen = false

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(0.55)) }
                    // The highlight: light falling on the top of the glass.
                    shape.fill(LinearGradient(colors: [.white.opacity(scheme == .dark ? 0.16 : 0.32), .clear], startPoint: .top, endPoint: .center))
                    // The sheen: a narrow band of light that drifts across.
                    GeometryReader { geometry in
                        LinearGradient(colors: [.clear, .white.opacity(0.16), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: geometry.size.width * 0.45)
                            .offset(x: sheen ? geometry.size.width * 1.2 : -geometry.size.width * 0.6)
                    }
                    .clipShape(shape)
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                // The rim: bright where the light comes from, fading toward the bottom.
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.22)], startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.35 : 0.14), radius: 14, y: 6)
            .onAppear {
                withAnimation(.easeInOut(duration: 4.5).repeatForever(autoreverses: false).delay(1.5)) { sheen = true }
            }
    }
}

/// A capsule button of glass with an icon and a label that never wraps; it presses in and taps the finger.
struct DevilGlassButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .foregroundStyle(prominent ? Color.white : Color.devil)
            .capsuleGlass(tint: prominent ? Color.devil : nil)
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .onChange(of: configuration.isPressed) { pressed in
                if pressed { Haptics.tap() }
            }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
}

/// A slowly moving field of the cover's colours behind the player: a mesh gradient on iOS 18, blurred colour
/// clouds before it. The motion is an animated value, drawn by the GPU; nothing is laid out per frame.
struct AmbientBackground: View {
    let palette: [UIColor]
    var dim: Double = 0.35
    @State private var drift = false

    private var colors: [Color] {
        let base = palette.isEmpty ? [UIColor.darkGray] : palette
        return (0..<3).map { Color(uiColor: base[$0 % base.count].playerBackground(darker: $0 == 2)) }
    }

    var body: some View {
        ZStack {
            if #available(iOS 18.0, *) {
                MeshGradient(width: 3, height: 3, points: points, colors: meshColors)
            } else {
                clouds
            }
            Color.black.opacity(dim)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 9).repeatForever(autoreverses: true)) { drift = true }
        }
        .animation(.easeInOut(duration: 0.8), value: palette)
    }

    private var points: [SIMD2<Float>] {
        let shift: Float = drift ? 0.12 : -0.08
        return [
            [0, 0], [0.5 + shift, 0], [1, 0],
            [0, 0.45 - shift], [0.5 - shift, 0.5 + shift], [1, 0.55 + shift],
            [0, 1], [0.5 + shift, 1], [1, 1],
        ]
    }

    private var meshColors: [Color] {
        let c = colors
        return [c[0], c[1], c[0], c[1], c[0], c[2], c[2], c[1], c[2]]
    }

    private var clouds: some View {
        GeometryReader { geometry in
            let side = max(geometry.size.width, geometry.size.height)
            ZStack {
                colors[2]
                Circle().fill(colors[0]).frame(width: side * 0.9).offset(x: drift ? -side * 0.15 : side * 0.1, y: -side * 0.25)
                Circle().fill(colors[1]).frame(width: side * 0.8).offset(x: drift ? side * 0.2 : -side * 0.1, y: side * 0.15)
            }
            .blur(radius: 70)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .drawingGroup()
        }
    }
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
