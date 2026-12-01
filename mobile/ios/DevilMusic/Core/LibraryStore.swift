import SwiftUI

/// The library as the views see it. The core keeps it (library.json, the desktop's music profile format) and
/// answers every change with the whole new library, which is published here.
@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var snapshot = LibrarySnapshot(liked: [], playlists: [], collections: [], recent: [], synced: [])
    @Published private(set) var accounts = AccountStatus(youtube: false, spotify: false)
    @Published private(set) var syncing: AccountService?
    /// The last failure, shown once as an alert.
    @Published var message: String?
    /// A short success message shown at the top for a moment.
    @Published var banner: String?

    private(set) var likedIDs: Set<String> = []
    private(set) var savedIDs: Set<String> = []

    func load() {
        apply { try librarySnapshot() }
        refreshAccounts()
    }

    func refreshAccounts() {
        if let status = try? accountStatus() { accounts = status }
    }

    private func apply(_ change: () throws -> LibrarySnapshot) {
        do { publish(try change()) } catch { message = Core.message(for: error) }
    }

    private func publish(_ new: LibrarySnapshot) {
        snapshot = new
        likedIDs = Set(new.liked.map(\.id))
        savedIDs = Set(new.collections.map(\.id))
    }

    // MARK: Songs

    func isLiked(_ item: MediaItem) -> Bool { likedIDs.contains(item.id) }

    func toggleLike(_ item: MediaItem) {
        guard item.isStreamable else { return }
        let liked = !isLiked(item)
        apply { try setLiked(item: item, liked: liked) }
    }

    func recordPlay(_ item: MediaItem) {
        guard item.isStreamable, let new = try? notePlayed(item: item) else { return }
        publish(new)
    }

    func clearRecent() { apply { try clearHistory() } }

    /// How far a song got before it ended or the listener moved on (the desktop's taste: plays and score).
    func recordListening(_ item: MediaItem, seconds: Double, duration: Double, skipped: Bool) {
        guard item.isStreamable else { return }
        try? noteListened(item: item, seconds: seconds, durationSeconds: duration, skipped: skipped)
    }

    // MARK: Albums, artists, catalog playlists

    func isSaved(_ item: MediaItem) -> Bool { savedIDs.contains(item.id) }

    func toggleSaved(_ item: MediaItem) {
        let saved = !isSaved(item)
        apply { try setSaved(item: item, saved: saved) }
    }

    // MARK: Playlists

    func playlist(_ id: String) -> Playlist? { snapshot.playlists.first { $0.id == id } }
    func syncedList(_ id: String) -> SyncedList? { snapshot.synced.first { $0.id == id } }

    @discardableResult
    func makePlaylist(named name: String, with items: [MediaItem]) -> String? {
        do {
            let created = try createPlaylist(name: name, items: items.filter(\.isStreamable))
            publish(created.snapshot)
            return created.id
        } catch {
            message = Core.message(for: error)
            return nil
        }
    }

    func renameList(_ id: String, to name: String) { apply { try renamePlaylist(id: id, name: name) } }
    func deleteList(_ id: String) { apply { try deletePlaylist(id: id) } }
    func add(_ items: [MediaItem], toList id: String) { apply { try addToPlaylist(id: id, items: items.filter(\.isStreamable)) } }
    func remove(songID: String, fromList id: String) { apply { try removeFromPlaylist(id: id, songId: songID) } }

    func move(inList id: String, from source: IndexSet, to destination: Int) {
        guard var ids = playlist(id)?.items.map(\.id) else { return }
        ids.move(fromOffsets: source, toOffset: destination)
        apply { try reorderPlaylist(id: id, songIds: ids) }
    }

    // MARK: Desktop profile

    func exportProfile() -> String? {
        do { return try exportLibrary() } catch { message = Core.message(for: error); return nil }
    }

    func importProfile(_ text: String, replace: Bool) -> ImportSummary? {
        do {
            let summary = try importLibrary(text: text, replace: replace)
            publish(summary.snapshot)
            return summary
        } catch {
            message = Core.message(for: error)
            return nil
        }
    }

    // MARK: Accounts

    /// Reads the account's liked songs and playlists into the library (one read at a time).
    func sync(_ service: AccountService) async {
        guard syncing == nil else { return }
        syncing = service
        defer { syncing = nil }
        do { publish(try await syncAccount(service: service)) } catch { message = Core.message(for: error) }
    }

    /// Syncs with desktop Devil Music from its QR code (both libraries end up with both sides' songs).
    func syncDesktop(_ link: String) async -> Result<SyncSummary, SyncFailure> {
        do {
            let summary = try await syncWithDesktop(link: link)
            publish(summary.snapshot)
            return .success(summary)
        } catch {
            return .failure(SyncFailure(text: Core.message(for: error)))
        }
    }

    func signOutOf(_ service: AccountService) {
        apply { try signOut(service: service) }
        refreshAccounts()
    }
}
