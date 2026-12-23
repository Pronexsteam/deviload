import SwiftUI

/// The sheet of "Share → Deviload": what was shared, Video or Audio, then what happened. Compiled into the share
/// extension and into the app (for its CI screenshot), each with its own Localizable.strings.
struct ShareCard: View {
    enum Stage: Equatable {
        /// Waiting for Video or Audio.
        case choose
        /// Handing the link to Devil Music.
        case opening
        /// The link waits in the App Group; Devil Music starts it when it is opened.
        case waiting
        /// Nothing could take the link (no App Group, the app did not open).
        case failed
        /// Nothing to download was shared.
        case empty
    }

    let title: String?
    let link: String?
    let stage: Stage
    var pick: (String) -> Void = { _ in }
    var copy: () -> Void = {}
    var close: () -> Void = {}

    // The same page, plate and ink as in the app; the extension is built without the app's Look.swift.
    private static let page = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.063, green: 0.043, blue: 0.051, alpha: 1) : UIColor(red: 0.984, green: 0.969, blue: 0.937, alpha: 1) })
    private static let plate = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.07) : UIColor(red: 0.165, green: 0.129, blue: 0.110, alpha: 0.06) })
    private static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.965, green: 0.961, blue: 0.953, alpha: 1) : UIColor(red: 0.165, green: 0.129, blue: 0.110, alpha: 1) })

    /// A key of the sheet: the main one in the colour of the words, the other a quiet plate.
    private struct Key: ButtonStyle {
        var main = false
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.body.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 18)
                .frame(minHeight: 50)
                .foregroundStyle(main ? ShareCard.page : ShareCard.ink)
                .background(main ? ShareCard.ink : ShareCard.plate, in: Capsule())
                .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "link")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Self.ink)
                    .frame(width: 34, height: 34)
                    .background(Self.plate, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(verbatim: "Deviload").font(.headline)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Cancel"))
            }

            if let link {
                VStack(alignment: .leading, spacing: 4) {
                    if let title, !title.isEmpty {
                        Text(verbatim: title).font(.subheadline.weight(.semibold)).lineLimit(2)
                    }
                    Text(verbatim: link).font(.footnote).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Self.plate, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            switch stage {
            case .choose, .opening:
                HStack(spacing: 12) {
                    Button { pick("video") } label: {
                        Label("Video file", systemImage: "film").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Key(main: true))
                    Button { pick("audio") } label: {
                        Label("Audio", systemImage: "music.note").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Key())
                }
                .disabled(stage == .opening)
                if stage == .opening {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Opening Devil Music\u{2026}").font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Devil Music downloads it and keeps it in the Files app.").font(.footnote).foregroundStyle(.secondary)
                }
            case .waiting:
                Label("Added \u{2014} open Devil Music to start", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Self.ink)
                Button(action: close) { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(Key(main: true))
            case .failed:
                Text("Could not hand the link to Devil Music. Copy it and paste it in the Downloads tab.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(action: copy) { Label("Copy Link", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(Key(main: true))
            case .empty:
                Text("No link was found in what you shared.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(Self.page, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .padding(16)
    }
}
