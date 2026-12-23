import SwiftUI

/// The look of 2.20 on the phone, in one place. One page colour (near-black or ivory), one quiet plate for what lies
/// on it, glass only for what floats (the mini player, the keys of the player), and red only for what is alive:
/// the progress of a song, a like, a download on its way. The main key is the colour of the words, as on the desktop.
enum Look {
    /// From the edges of the screen to what is read.
    static let margin: CGFloat = 20
    /// Cards and plates.
    static let card: CGFloat = 14
    /// A press answers at once and without a bounce.
    static let press: Animation = .easeOut(duration: 0.14)
}

extension Color {
    /// The page: near-black with a little warmth, or ivory in the light.
    static let page = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.063, green: 0.043, blue: 0.051, alpha: 1)
            : UIColor(red: 0.984, green: 0.969, blue: 0.937, alpha: 1)
    })
    /// What lies on the page: a tile, a card, the ground of a sign.
    static let plate = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.07)
            : UIColor(red: 0.165, green: 0.129, blue: 0.110, alpha: 0.06)
    })
    /// The colour of the words, and of the main key.
    static let ink = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.965, green: 0.961, blue: 0.953, alpha: 1)
            : UIColor(red: 0.165, green: 0.129, blue: 0.110, alpha: 1)
    })
}

extension View {
    /// The page colour behind a list or a scrolling page.
    func devilPage() -> some View {
        scrollContentBackground(.hidden).background { PageGround(tone: nil) }
    }

    /// The same, lit from above by the song that plays. Only inside the four tabs, where the player is in reach.
    func devilPageLit() -> some View { modifier(LitPage()) }
}

/// The page colour, and over its top a still wash of the song's colour that fades out downwards.
struct PageGround: View {
    let tone: UIColor?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .top) {
            Color.page
            if let tone {
                // On ivory the same colour needs less of itself to be seen.
                LinearGradient(colors: [Color(uiColor: tone).opacity(scheme == .dark ? 0.34 : 0.18), Color(uiColor: tone).opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 360)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.8), value: tone)
    }
}

private struct LitPage: ViewModifier {
    @EnvironmentObject private var player: PlayerModel

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background { PageGround(tone: player.current == nil ? nil : player.palette.first) }
    }
}

/// A key with words on it: the main one is the colour of the words, the others are a quiet plate.
struct DevilKey: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .foregroundStyle(main ? Color.page : Color.ink)
            .background(main ? Color.ink : Color.plate, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Look.press, value: configuration.isPressed)
    }
}

/// The ground of a sign in a tile or an empty page.
struct SignPlate: View {
    let symbol: String
    var side: CGFloat = 38
    var tone: Color = .ink

    var body: some View {
        RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
            .fill(Color.plate)
            .frame(width: side, height: side)
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: side * 0.44, weight: .semibold))
                    .foregroundStyle(tone)
            }
    }
}
