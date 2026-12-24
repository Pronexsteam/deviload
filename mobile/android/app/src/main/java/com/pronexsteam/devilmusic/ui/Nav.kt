package com.pronexsteam.devilmusic.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.SnapshotStateList
import com.pronexsteam.devilmusic.core.AccountService
import com.pronexsteam.devilmusic.core.BrowseLink
import com.pronexsteam.devilmusic.core.ItemKind
import com.pronexsteam.devilmusic.core.ListeningStats
import com.pronexsteam.devilmusic.core.Track

/** Where a card or a row leads. */
sealed interface Place {
    data class Page(val item: Track) : Place
    data class Link(val link: BrowseLink, val title: String) : Place
    /** An artist or album known only by name: found with one search when opened. */
    data class Lookup(val kind: ItemKind, val query: String, val title: String) : Place
    data class Playlist(val id: String) : Place
    data class Synced(val id: String) : Place
    data class Saved(val kind: ItemKind) : Place
    data object Liked : Place
    data object Downloaded : Place
    data object Recent : Place
    data object Playlists : Place
    data object Local : Place
    data object Mixes : Place
    /** The songs of a playlist, or the playlists themselves, to be put in order. */
    data class Order(val playlist: String?) : Place
    data object Stats : Place
    data object Options : Place
}

/** A page that was opened, with a number of its own: the same album opened again starts at its top. */
class Step(val place: Place) { val id = ++count; private companion object { var count = 0 } }

enum class Tab { HOME, SEARCH, LINKS, LIBRARY }

/** A song's or a page's own menu; `playlist` is set inside one of the listener's playlists. */
data class Menu(val item: Track, val playlist: String? = null)

/** What lies over everything: the whole screen is its own. */
sealed interface Over {
    data class SignIn(val service: AccountService) : Over
    /** The computer's code: read by the camera here, or already read by the phone's own camera app. */
    data class Scan(val link: String? = null) : Over
    data object Listen : Over
    data object Clip : Over
    data class Wrapped(val stats: ListeningStats) : Over
}

/** The tabs with their pages, and the sheets over everything. */
object Nav {
    var tab by mutableStateOf(Tab.HOME)
    private val stacks: Map<Tab, SnapshotStateList<Step>> = Tab.entries.associateWith { mutableStateListOf<Step>() }
    val stack: SnapshotStateList<Step> get() = stacks.getValue(tab)
    /** Whether the last step went deeper: the pages move accordingly. */
    var forward by mutableStateOf(true)
    /** The full player over the app. */
    var player by mutableStateOf(false)
    var menu by mutableStateOf<Menu?>(null)
    /** Songs waiting for a playlist to be chosen. */
    var picking by mutableStateOf<List<Track>?>(null)
    var sound by mutableStateOf(false)
    var looks by mutableStateOf(false)
    /** The line of the words that becomes a card. */
    var card by mutableStateOf<String?>(null)
    /** The playlist whose menu is open. */
    var list by mutableStateOf<String?>(null)
    var over by mutableStateOf<Over?>(null)
    /** Words to be searched for, from another page. */
    var query by mutableStateOf<String?>(null)
    /** The download by link whose menu is open. */
    var job by mutableStateOf<String?>(null)
    /** Pressing the search tab again puts the cursor in the field. */
    var askSearch by mutableStateOf(0)

    fun open(place: Place) {
        forward = true
        player = false
        if (stack.lastOrNull()?.place != place) stack.add(Step(place))
    }

    fun search(text: String) { player = false; over = null; tab = Tab.SEARCH; stack.clear(); query = text }

    fun back(): Boolean {
        forward = false
        if (stack.isNotEmpty()) { stack.removeAt(stack.lastIndex); return true }
        if (tab != Tab.HOME) { tab = Tab.HOME; return true }
        return false
    }

    fun choose(next: Tab) {
        if (next == tab) { forward = false; if (stack.isEmpty() && next == Tab.SEARCH) askSearch++; stack.clear() } else tab = next
    }
}
