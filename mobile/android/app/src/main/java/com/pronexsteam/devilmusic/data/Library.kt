package com.pronexsteam.devilmusic.data

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

/**
 * The library as the pages see it. The core keeps it (library.json, the desktop's music profile format) and answers
 * every change with the whole new library. Changes go to the core one after another, off the main thread.
 */
object Library {
    var snapshot by mutableStateOf(LibrarySnapshot(emptyList(), emptyList(), emptyList(), emptyList(), emptyList()))
        private set
    private var liked by mutableStateOf(emptySet<String>())
    private var saved by mutableStateOf(emptySet<String>())
    /** The last failure, shown once. */
    var message by mutableStateOf<String?>(null)

    var accounts by mutableStateOf(AccountStatus(youtube = false, spotify = false))
        private set
    /** The account whose lists are being fetched. */
    var syncing by mutableStateOf<AccountService?>(null)
        private set

    private val turn: CoroutineDispatcher = Dispatchers.IO.limitedParallelism(1)

    fun load() { change { librarySnapshot() }; look() }

    // region Accounts

    private fun look() { DevilApp.scope.launch { withContext(turn) { runCatching { accountStatus() }.getOrNull() }?.let { accounts = it } } }
    fun isIn(service: AccountService) = if (service == AccountService.SPOTIFY) accounts.spotify else accounts.youtube

    /** Whether these cookies are a sign-in; it is then kept on this phone, readable by the app alone. */
    suspend fun signIn(service: AccountService, cookies: List<WebCookie>): Boolean = withContext(turn) { saveSignIn(service, cookies) }.also { if (it) accounts = withContext(turn) { accountStatus() } }

    /** Brings the account's liked songs and playlists. */
    fun sync(service: AccountService) {
        if (syncing != null) return
        syncing = service
        DevilApp.scope.launch {
            try { publish(syncAccount(service)); message = t("Your lists are here") } catch (error: Exception) { message = Core.words(error) } finally { syncing = null }
        }
    }

    fun leave(service: AccountService) { change { signOut(service) }; look() }

    /** The likes and playlists of the computer and of this phone, on both. */
    suspend fun meet(link: String): SyncSummary = syncWithDesktop(link).also { publish(it.snapshot) }

    // endregion

    /** Brings over what the app before 1.0 kept, once. What cannot be brought now is tried again at the next start. */
    fun takeOld(files: File) {
        if (!OldLibrary.isHere(files)) { Settings.oldLibraryTaken = true; return }
        DevilApp.scope.launch {
            try {
                withContext(turn) { OldLibrary.profile(files, t("Library"))?.let { importLibrary(it, false).snapshot } }?.let(::publish)
                Settings.oldLibraryTaken = true
            } catch (error: Exception) { message = Core.words(error) }
        }
    }

    private fun change(work: () -> LibrarySnapshot) {
        DevilApp.scope.launch {
            try { publish(withContext(turn) { work() }) } catch (error: Exception) { message = Core.words(error) }
        }
    }

    private fun publish(new: LibrarySnapshot) {
        snapshot = new
        liked = new.liked.mapTo(HashSet()) { it.id }
        saved = new.collections.mapTo(HashSet()) { it.id }
    }

    fun isLiked(item: Track) = item.id in liked
    fun isSaved(item: Track) = item.id in saved

    fun toggleLike(item: Track) {
        if (!item.isStreamable) return
        val now = !isLiked(item)
        // The heart answers at once; the core's answer replaces this a moment later.
        liked = if (now) liked + item.id else liked - item.id
        change { setLiked(item, now) }
    }

    fun toggleSaved(item: Track) {
        val now = !isSaved(item)
        saved = if (now) saved + item.id else saved - item.id
        change { setSaved(item, now) }
    }

    fun played(item: Track) { if (item.canFile) change { notePlayed(item) } }

    /** How far a song got before it ended or the listener moved on: the taste behind the home page and statistics. */
    fun listened(item: Track, seconds: Double, length: Double, skipped: Boolean) {
        if (!item.canFile) return
        DevilApp.scope.launch { withContext(turn) { runCatching { noteListened(item, seconds, length, skipped) } } }
    }

    fun clearRecent() = change { clearHistory() }
    fun clearStats() = change { clearListeningStats(); librarySnapshot() }

    fun playlist(id: String) = snapshot.playlists.firstOrNull { it.id == id }
    fun make(name: String, items: List<Track>) = change { createPlaylist(name, items.filter { it.canFile }).snapshot }
    fun rename(id: String, name: String) = change { renamePlaylist(id, name) }
    fun delete(id: String) = change { deletePlaylist(id) }
    fun pin(id: String, on: Boolean) = change { setPlaylistPinned(id, on) }
    fun add(items: List<Track>, id: String) = change { addToPlaylist(id, items.filter { it.canFile }) }
    fun remove(song: String, id: String) = change { removeFromPlaylist(id, song) }
    fun order(id: String, songs: List<String>) = change { reorderPlaylist(id, songs) }
    fun orderLists(ids: List<String>) = change { reorderPlaylists(ids) }

    /** Files a playlist in a folder; null takes it out. */
    fun file(id: String, folder: String?) = change { setPlaylistFolder(id, folder) }
    fun renameFolder(old: String, new: String) = change { renamePlaylistFolder(old, new) }
    fun dropFolder(name: String) = change { snapshot.playlists.filter { it.folder.equals(name, true) }.fold(snapshot) { _, list -> setPlaylistFolder(list.id, null) } }

    class Folder(val name: String, val lists: List<Playlist>)

    /** The playlists as they are shown: folders by name, then those outside of any; pinned ones first inside each. */
    fun groups(): Pair<List<Folder>, List<Playlist>> {
        val (filed, loose) = snapshot.playlists.partition { !it.folder.isNullOrBlank() }
        val order = java.text.Collator.getInstance()
        val folders = filed.groupBy { it.folder!!.lowercase() }.values.map { lists -> Folder(lists.first().folder!!, lists.sortedByDescending { it.pinned }) }.sortedWith { a, b -> order.compare(a.name, b.name) }
        return folders to loose.sortedByDescending { it.pinned }
    }

    suspend fun export(): String = withContext(turn) { exportLibrary() }
    suspend fun import(text: String, replace: Boolean = false): ImportSummary = withContext(turn) { importLibrary(text, replace) }.also { publish(it.snapshot) }
}
