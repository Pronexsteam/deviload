package com.pronexsteam.devilmusic.core

import com.pronexsteam.devilmusic.Words
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import org.rustls.platformverifier.CertificateVerifier

/**
 * The Rust core (mobile/core) as the app uses it. Every call is a deliberate action of the listener: nothing here
 * retries on its own, and `Limited` means waiting, never asking again sooner.
 */
object Core {
    private val language get() = Words.language

    /** The home follows the listener and the whole world, never a country. With an account it is the account's own. */
    fun homeNow(account: Boolean): HomePage? = runCatching { if (account) homePageCached(language, true) else homeWorldCached(language) }.getOrNull()
    suspend fun homeFresh(account: Boolean, force: Boolean): HomePage = if (account) homePage(language, true, force) else homeWorld(language, force)
    val genres: List<Track> by lazy { runCatching { worldGenres() }.getOrDefault(emptyList()) }
    suspend fun match(item: Track): Track? = matchSong(item.id, item.title, item.artists, item.durationSeconds, language)
    suspend fun find(query: String, filter: SearchFilter): CatalogPage = search(query, filter, language, null)
    suspend fun ideas(query: String): List<String> = suggestions(query, language)
    suspend fun page(item: Track): CatalogPage = openItem(item.kind, item.id, language, false)
    suspend fun page(link: BrowseLink): CatalogPage = openLink(link, language)

    /** The song through the core's local relay. `refresh` asks for a new link after the old one failed. */
    suspend fun audio(id: String, refresh: Boolean = false): StreamInfo = stream(id, refresh)

    /** The song's music video, or null when it has none. */
    suspend fun clip(item: Track): String? = clipForSong(item, language)

    /** The addresses to try for a cover, best first (a large still may not exist; then the next one). */
    fun covers(url: String, pixels: Int): List<String> = if (url.isEmpty()) emptyList() else artworkCandidates(url, pixels.coerceIn(64, 2048).toUInt())

    /** Words for an error, from the core's own message when it has one. */
    fun words(error: Throwable): String = when (error) {
        is CoreException.Limited -> error.reason
        // A refused certificate looks like a broken network from the core; the real reason is said with it.
        is CoreException.Failed -> CertificateVerifier.refusal?.let { "${error.reason}\n$it" } ?: error.reason
        is CoreException.NotStarted -> t("Devil Music is still starting")
        is CoreException.Cancelled, is CancellationException -> t("Cancelled")
        else -> error.message ?: error.javaClass.simpleName
    }
}
