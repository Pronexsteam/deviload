import SwiftUI
import WebKit

/// Signing in to YouTube (Google) or Spotify in a private web view, as the Tauri phone build does
/// (mobile/src-tauri/src/accounts.rs): nothing is stored by the web view itself; once the site shows the account,
/// its cookies go to the core, which keeps only that account's sign-in in the app's own file. The app never sees
/// or stores the password: it is typed into the site's own page.
struct SignInView: View {
    let service: AccountService
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true

    var body: some View {
        NavigationStack {
            SignInWebView(service: service, loading: $loading) {
                library.refreshAccounts()
                dismiss()
                Task { await library.sync(service) }
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(Text(verbatim: service.displayName))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.fill").font(.caption)
                        Text(verbatim: service == .youTube ? "accounts.google.com" : "accounts.spotify.com").font(.subheadline)
                        if loading { ProgressView().controlSize(.small) }
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear { ScreenshotMode.readyLater("signin", after: 8) }
    }
}

private struct SignInWebView: UIViewRepresentable {
    let service: AccountService
    @Binding var loading: Bool
    let onSignedIn: () -> Void

    // The desktop's addresses (accounts.rs).
    static let youtubeSignIn = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")!
    static let spotifySignIn = URL(string: "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F")!
    /// Google refuses to sign in inside a web view whose agent does not name Safari, which WKWebView's own does not.
    static let safariAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = Self.safariAgent
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        view.load(URLRequest(url: service == .youTube ? Self.youtubeSignIn : Self.spotifySignIn))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: SignInWebView
        /// Once per sheet, so a Google page that keeps coming back cannot loop.
        private var redirected = false
        private var finished = false

        init(parent: SignInWebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            parent.loading = true
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            parent.loading = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            parent.loading = false
            let host = webView.url?.host?.lowercased() ?? ""
            switch parent.service {
            case .youTube:
                // After the password Google may show its own pages (a security checkup) instead of returning to
                // YouTube; those are past the sign-in, so continue to YouTube, where it is saved.
                let googlePage = (host == "google.com" || host.hasSuffix(".google.com")) && host != "accounts.google.com"
                if googlePage && !redirected {
                    redirected = true
                    webView.load(URLRequest(url: SignInWebView.youtubeSignIn))
                    return
                }
                if host == "youtube.com" || host.hasSuffix(".youtube.com") { capture(from: webView) }
            case .spotify:
                if host == "open.spotify.com" { capture(from: webView) }
            }
        }

        private func capture(from webView: WKWebView) {
            guard !finished else { return }
            let store = webView.configuration.websiteDataStore.httpCookieStore
            let service = parent.service
            Task { @MainActor in
                let cookies = await store.allCookies()
                let records = cookies.map { cookie in
                    WebCookie(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path,
                              secure: cookie.isSecure, expires: cookie.expiresDate.map { Int64($0.timeIntervalSince1970) })
                }
                guard !self.finished, (try? saveSignIn(service: service, cookies: records)) == true else { return }
                self.finished = true
                self.parent.onSignedIn()
            }
        }
    }
}
