import SwiftUI
import WebKit

/// Signing in to YouTube (Google) or Spotify in a private web view, as the Tauri phone build does
/// (mobile/src-tauri/src/accounts.rs). The sign-in is looked for after every page load, whenever the web view's
/// cookies change and every two seconds while the sheet is open: once the account's cookies are there (YouTube:
/// LOGIN_INFO or the SAPISID pair on youtube.com; Spotify: sp_dc), the core keeps them in the app's own file, the
/// sheet closes by itself and the library sync starts. "Done" runs the same check. The password is typed into the
/// site's own page; the app never sees it, and cookie values are never logged.
struct SignInView: View {
    let service: AccountService
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session = SignInSession()
    @State private var notYet = false

    var body: some View {
        NavigationStack {
            SignInWebView(service: service, session: session)
                .ignoresSafeArea(edges: .bottom)
                .devilPage()
                .navigationTitle(Text(verbatim: service.displayName))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill").font(.caption)
                            Text(verbatim: session.host.isEmpty ? (service == .youTube ? "accounts.google.com" : "accounts.spotify.com") : session.host)
                                .font(.subheadline)
                                .lineLimit(1)
                            if session.loading { ProgressView().controlSize(.small) }
                        }
                        .foregroundStyle(.secondary)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            Task {
                                if await session.check() == false { notYet = true }
                            }
                        }
                    }
                }
                .alert("Not signed in yet", isPresented: $notYet) {
                    Button("OK", role: .cancel) {}
                } message: {
                    if service == .youTube {
                        Text("Finish signing in on the Google page. When YouTube opens with your account, the sheet closes by itself.")
                    } else {
                        Text("Finish signing in on the Spotify page. When the Spotify player opens, the sheet closes by itself.")
                    }
                }
        }
        .onAppear {
            session.service = service
            session.onSignedIn = {
                library.refreshAccounts()
                library.banner = String(localized: "Signed in to \(service.displayName)")
                dismiss()
                Task { await library.sync(service) }
            }
            ScreenshotMode.readyLater("signin", after: 8)
        }
        .onDisappear { session.stop() }
    }
}

/// Watches one sign-in: the web view's cookie store, its page loads and a two-second timer.
@MainActor
final class SignInSession: NSObject, ObservableObject, WKHTTPCookieStoreObserver {
    @Published var loading = true
    @Published var host = ""
    var service: AccountService = .youTube
    var onSignedIn: () -> Void = {}
    weak var store: WKHTTPCookieStore?
    private var finished = false
    private var checking = false
    private var timer: Timer?

    func attach(_ store: WKHTTPCookieStore) {
        self.store = store
        store.add(self)
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in _ = await self?.check() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        store?.remove(self)
    }

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor [weak self] in _ = await self?.check() }
    }

    /// Reads every cookie of the web view's own store (HTTP-only ones too) and hands them to the core. True once
    /// they hold the sign-in.
    @discardableResult
    func check() async -> Bool {
        if finished { return true }
        guard !checking, let store else { return false }
        checking = true
        defer { checking = false }
        let cookies = await store.allCookies()
        let records = cookies.map { cookie in
            WebCookie(name: cookie.name, value: cookie.value, domain: cookie.domain, path: cookie.path,
                      secure: cookie.isSecure, expires: cookie.expiresDate.map { Int64($0.timeIntervalSince1970) })
        }
        guard !finished, (try? saveSignIn(service: service, cookies: records)) == true else { return false }
        finished = true
        stop()
        onSignedIn()
        return true
    }
}

private struct SignInWebView: UIViewRepresentable {
    let service: AccountService
    let session: SignInSession

    // The desktop's addresses (accounts.rs).
    static let youtubeSignIn = URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fwww.youtube.com%2F")!
    static let spotifySignIn = URL(string: "https://accounts.spotify.com/login?continue=https%3A%2F%2Fopen.spotify.com%2F")!
    /// Google refuses to sign in inside a web view whose agent does not name Safari, which WKWebView's own does not.
    static let safariAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator { Coordinator(session: session, service: service) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.customUserAgent = Self.safariAgent
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = true
        // The same store the web view writes its cookies to.
        session.attach(configuration.websiteDataStore.httpCookieStore)
        view.load(URLRequest(url: service == .youTube ? Self.youtubeSignIn : Self.spotifySignIn))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let session: SignInSession
        let service: AccountService
        /// Once per sheet, so a Google page that keeps coming back cannot loop.
        private var redirected = false

        init(session: SignInSession, service: AccountService) {
            self.session = session
            self.service = service
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            session.loading = true
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            session.loading = false
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            session.loading = false
            let host = webView.url?.host?.lowercased() ?? ""
            session.host = host
            if service == .youTube {
                // After the password Google may show its own pages (a security checkup) instead of returning to
                // YouTube; those are past the sign-in, so continue to YouTube, where its own cookies are set.
                let googlePage = (host == "google.com" || host.hasSuffix(".google.com")) && host != "accounts.google.com"
                if googlePage && !redirected {
                    redirected = true
                    webView.load(URLRequest(url: SignInWebView.youtubeSignIn))
                    return
                }
            }
            Task { @MainActor in
                if await session.check() { return }
                // Cookies set by the last response can reach the store a moment later.
                try? await Task.sleep(nanoseconds: 800_000_000)
                await session.check()
            }
        }
    }
}
