import SwiftUI

/// One line of text that glides sideways when it is too long to fit, as Apple Music's titles do: still when it
/// fits; otherwise it waits two seconds, moves left at a calm constant speed until the copy that follows it takes
/// its place (so the loop is seamless), and waits again. Soft fades cover both edges while it can move. It stays
/// still off screen, with the app in the background, and with Reduce Motion (then it is cut with an ellipsis).
/// Only an offset is animated, so nothing is laid out again per frame.
struct MarqueeText: View {
    let text: String
    var font: Font = .body
    /// Points per second.
    var speed: CGFloat = 30
    var delay: Double = 2
    var gap: CGFloat = 36

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var textWidth: CGFloat = 0
    @State private var boxWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var onScreen = false

    private var overflows: Bool { textWidth > boxWidth + 0.5 && boxWidth > 0 }
    private var moves: Bool { overflows && !reduceMotion }
    private var running: Bool { moves && onScreen && scenePhase == .active }

    var body: some View {
        // The single line sets the height; the box takes the width it is offered.
        Text(verbatim: text)
            .font(font)
            .lineLimit(1)
            .hidden()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { box in Color.clear.preference(key: BoxWidthKey.self, value: box.size.width) })
            .overlay(alignment: .leading) {
                if moves {
                    HStack(spacing: gap) {
                        Text(verbatim: text)
                        Text(verbatim: text).accessibilityHidden(true)
                    }
                    .font(font)
                    .lineLimit(1)
                    .fixedSize()
                    .offset(x: offset)
                } else {
                    Text(verbatim: text).font(font).lineLimit(1).truncationMode(.tail)
                }
            }
            .background(alignment: .leading) {
                // The text's own width, measured once per text and font.
                Text(verbatim: text).font(font).lineLimit(1).fixedSize().hidden()
                    .background(GeometryReader { line in Color.clear.preference(key: TextWidthKey.self, value: line.size.width) })
            }
            .clipped()
            .mask(edgeFade)
            .onPreferenceChange(BoxWidthKey.self) { boxWidth = $0 }
            .onPreferenceChange(TextWidthKey.self) { textWidth = $0 }
            .onAppear { onScreen = true }
            .onDisappear { onScreen = false }
            .task(id: Loop(text: text, running: running, width: textWidth)) { await loop() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: text))
    }

    @ViewBuilder
    private var edgeFade: some View {
        if moves {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                                   .init(color: .black, location: 0.92), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        } else {
            Color.black
        }
    }

    private func loop() async {
        rest()
        guard running else { return }
        let distance = textWidth + gap
        let duration = Double(distance / max(speed, 1))
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { break }
            withAnimation(.linear(duration: duration)) { offset = -distance }
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { break }
            // The copy now stands where the text started: going back is not visible.
            rest()
        }
        rest()
    }

    private func rest() {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { offset = 0 }
    }

    private struct Loop: Equatable { let text: String; let running: Bool; let width: CGFloat }
}

private struct BoxWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

private struct TextWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
