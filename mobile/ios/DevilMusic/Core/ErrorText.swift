import Foundation

/// The errors of the Rust core and of yt-dlp in the listener's language. Both write them in English; the English text
/// is the key in Localizable.strings (the section "Errors of the core and yt-dlp"). A text that is not there is shown
/// as it is.
enum ErrorText {
    static func localized(_ message: String) -> String {
        let whole = lookup(message)
        if whole != message { return whole }
        // "Could not save the library: No space left on device": the part before the colon is ours.
        guard let colon = message.range(of: ": ") else { return message }
        let head = String(message[..<colon.lowerBound])
        let words = lookup(head)
        return words == head ? message : words + String(message[colon.lowerBound...])
    }

    /// An error from yt-dlp. The common ones get plain words (yt-dlp's own advice is for a computer's command line);
    /// the original goes to the app's log.
    static func site(_ message: String) -> String {
        let known = lookup(message)
        if known != message { return known }
        guard let plain = plainWords(for: message.lowercased()) else { return localized(message) }
        // Addresses are left out of the log.
        let text = message.split(separator: " ").filter { !$0.contains("://") }.joined(separator: " ")
        Diagnostics.note("yt-dlp: \(text)")
        return plain
    }

    private static func lookup(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    private static func plainWords(for text: String) -> String? {
        func has(_ parts: [String]) -> Bool { parts.contains { text.contains($0) } }
        if has(["unsupported url"]) { return String(localized: "This site or link is not supported.") }
        if has(["login required", "log in", "sign in to", "--cookies"]) {
            return String(localized: "The site asks to sign in for this or is limiting guests. Try again later.")
        }
        if has(["private video", "video is private", "http error 404", "video unavailable"]) {
            return String(localized: "This video is private or was removed.")
        }
        if has(["timed out", "nodename nor servname", "network is unreachable", "network is down", "getaddrinfo"]) {
            return String(localized: "The site did not answer. Check your connection and try again.")
        }
        return nil
    }
}
