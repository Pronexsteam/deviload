import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// "Share → Deviload" from TikTok, Instagram, YouTube, Safari and other apps: takes the shared web address (or the
/// first one in shared text), asks Video or Audio, leaves the link in the App Group queue for Devil Music and
/// opens the app with devilmusic://download. An extension may not open apps directly; the app's own
/// UIApplication is reached through the responder chain, and when that fails the link simply waits until Devil
/// Music is opened.
final class ShareViewController: UIViewController {
    private final class Model: ObservableObject {
        @Published var title: String?
        @Published var link: String?
        @Published var stage: ShareCard.Stage = .choose
    }

    private let model = Model()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let root = Root(model: model, pick: { [weak self] in self?.pick($0) }, copy: { [weak self] in self?.copyLink() }, close: { [weak self] in self?.close() })
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)
        readInput()
    }

    private struct Root: View {
        @ObservedObject var model: Model
        let pick: (String) -> Void
        let copy: () -> Void
        let close: () -> Void

        var body: some View {
            VStack {
                Spacer(minLength: 0)
                ShareCard(title: model.title, link: model.link, stage: model.stage, pick: pick, copy: copy, close: close)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: What was shared

    private func readInput() {
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let title = items.lazy.compactMap { ($0.attributedContentText ?? $0.attributedTitle)?.string }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
        let providers = items.flatMap { $0.attachments ?? [] }
        Task { @MainActor in
            var found: String?
            for provider in providers where found == nil {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    found = await Self.load(provider, type: UTType.url.identifier).flatMap(Self.webLink)
                }
                if found == nil, provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    found = await Self.load(provider, type: UTType.plainText.identifier).flatMap(Self.webLink)
                }
            }
            if found == nil, let title { found = Self.webLink(title) }
            model.link = found
            // A title that is only the link again says nothing more.
            model.title = (title.flatMap { Self.webLink($0) } == found) ? nil : title
            model.stage = found == nil ? .empty : .choose
        }
    }

    private static func load(_ provider: NSItemProvider, type: String) async -> Any? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: type, options: nil) { item, _ in
                continuation.resume(returning: item as Any?)
            }
        }
    }

    /// An http(s) address from a URL, or the first one in a text.
    private static func webLink(_ item: Any) -> String? {
        if let url = item as? URL {
            if url.isFileURL, let text = try? String(contentsOf: url, encoding: .utf8) { return webLink(text) }
            return ["http", "https"].contains(url.scheme?.lowercased() ?? "") ? url.absoluteString : nil
        }
        let text: String
        if let string = item as? String { text = string } else if let data = item as? Data, let string = String(data: data, encoding: .utf8) { text = string } else { return nil }
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, options: [], range: range).compactMap(\.url)
            .first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }?.absoluteString
    }

    // MARK: Handing over

    private func pick(_ mode: String) {
        guard let address = model.link else { return }
        let link = SharedLink(id: UUID().uuidString, url: address, mode: mode, added: Date())
        let queued = SharedLinkQueue.add(link)
        model.stage = .opening
        guard let url = SharedLinkQueue.appURL(for: link) else {
            model.stage = queued ? .waiting : .failed
            return
        }
        openApp(url) { [weak self] opened in
            DispatchQueue.main.async {
                guard let self else { return }
                if opened {
                    self.extensionContext?.completeRequest(returningItems: nil)
                } else {
                    self.model.stage = queued ? .waiting : .failed
                }
            }
        }
    }

    /// UIApplication's open(_:options:completionHandler:), found through the responder chain and called by its
    /// selector: the method is marked unavailable to extensions at compile time.
    private func openApp(_ url: URL, done: @escaping (Bool) -> Void) {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, @escaping @convention(block) (Bool) -> Void) -> Void
                let open = unsafeBitCast(current.method(for: selector), to: Open.self)
                open(current, selector, url as NSURL, NSDictionary(), { opened in done(opened) })
                return
            }
            responder = current.next
        }
        done(false)
    }

    private func copyLink() {
        UIPasteboard.general.string = model.link
        close()
    }

    private func close() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
