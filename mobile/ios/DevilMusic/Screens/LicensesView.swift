import SwiftUI

/// Settings, Licenses: what the app is made of and under which terms. The texts are files in the app
/// (DevilMusic/Licenses); the one of the Rust crates is written by scripts/crate-licenses.py.
struct LicensesView: View {
    private struct Entry: Identifiable {
        let name: String
        let license: String
        /// The text's file in the app, without ".txt".
        let file: String
        var id: String { file }
    }

    private let entries: [Entry] = [
        Entry(name: "Deviload", license: "MIT", file: "license-deviload"),
        Entry(name: "yt-dlp", license: "Unlicense", file: "license-yt-dlp"),
        Entry(name: "certifi", license: "MPL-2.0", file: "license-certifi"),
        Entry(name: "Python", license: "PSF License 2", file: "license-python"),
        Entry(name: "OpenSSL", license: "Apache-2.0", file: "license-openssl"),
        Entry(name: "Rust crates", license: "MIT, Apache-2.0, ISC, BSD, MPL-2.0\u{2026}", file: "license-rust-crates"),
        Entry(name: "Mozilla Public License 2.0", license: "MPL-2.0", file: "license-mpl-2.0"),
    ]

    var body: some View {
        List {
            // The rows of a grouped list are our plates, not the system's grey.
            Group {
                ForEach(entries) { entry in
                    NavigationLink {
                        LicenseTextView(title: entry.name, file: entry.file)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.name)
                            Text(verbatim: entry.license).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .listRowBackground(Color.plate)
        }
        .devilPage()
        .navigationTitle(Text("Licenses"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One licence text. Shown paragraph by paragraph: the crates' file is long, and a lazy stack lays out only what is
/// on screen.
private struct LicenseTextView: View {
    let title: String
    let file: String
    @State private var paragraphs: [String] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(paragraphs.indices, id: \.self) { index in
                    Text(verbatim: paragraphs[index])
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(16)
        }
        .devilPage()
        .navigationTitle(Text(verbatim: title))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if paragraphs.isEmpty { paragraphs = Self.read(file) } }
    }

    private static func read(_ file: String) -> [String] {
        guard let url = Bundle.main.url(forResource: file, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.components(separatedBy: "\n\n").filter { !$0.isEmpty }
    }
}
