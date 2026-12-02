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

    private static let red = Color(red: 1, green: 0.176, blue: 0.333)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Self.red)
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
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            switch stage {
            case .choose, .opening:
                HStack(spacing: 12) {
                    Button { pick("video") } label: {
                        Label("Video file", systemImage: "film").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button { pick("audio") } label: {
                        Label("Audio", systemImage: "music.note").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
                .buttonBorderShape(.capsule)
                .tint(Self.red)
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
                    .foregroundStyle(.green)
                Button(action: close) { Text("Done").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .tint(Self.red)
            case .failed:
                Text("Could not hand the link to Devil Music. Copy it and paste it in the Downloads tab.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button(action: copy) { Label("Copy Link", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.capsule)
                    .tint(Self.red)
            case .empty:
                Text("No link was found in what you shared.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .padding(16)
    }
}
