package com.pronexsteam.devilmusic.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import com.pronexsteam.devilmusic.update.Updates
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Room under the clock and above the bars that float at the bottom. */
@Composable
fun pagePadding(top: Dp = 0.dp): PaddingValues {
    val up = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val down = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    return PaddingValues(top = up + top, bottom = down + TABS + (if (Playback.current != null) MINI + 8.dp else 0.dp) + 28.dp)
}

@Composable
fun PageHead(title: String, keys: @Composable () -> Unit = {}) =
    Row(Modifier.fillMaxWidth().padding(start = SIDE, end = 10.dp, top = 14.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Words(title, Type.page, Modifier.weight(1f))
        keys()
    }

/** What a page shows while it is asked for: kept over a turn of the tabs. */
private class Loaded<T>(first: T?) { var value by mutableStateOf(first); var failure by mutableStateOf<String?>(null); var busy by mutableStateOf(false) }

private suspend fun <T> Loaded<T>.load(work: suspend () -> T) {
    if (busy) return
    busy = true; failure = null
    try { value = work() } catch (error: Exception) { if (error is CancellationException) throw error; failure = Core.words(error) } finally { busy = false }
}

/** Pages that were opened stay for a while: going back shows them at once, without asking again. */
private val opened = android.util.LruCache<Any, Loaded<CatalogPage>>(24)

// region Home

private object HomeKept { val page = Loaded<HomePage>(null); var asked = false }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HomePageView() {
    val kept = HomeKept.page
    val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) {
        if (!HomeKept.asked) {
            HomeKept.asked = true
            // What is kept shows at once; the fresh shelves replace it when they arrive.
            if (kept.value == null) kept.value = Core.homeNow()?.takeIf { it.shelves.isNotEmpty() }
            DevilApp.scope.launch { kept.load { Core.homeFresh(false) } }
        }
    }
    PullToRefreshBox(kept.busy && kept.value != null && kept.value!!.shelves.isNotEmpty() && HomeKept.asked && pulled, { pulled = true; DevilApp.scope.launch { kept.load { Core.homeFresh(true) }; pulled = false } }, Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding(), verticalArrangement = Arrangement.spacedBy(30.dp)) {
            item("head") {
                Column {
                    PageHead(t("Home")) { SignKey(Signs.gear, t("Settings")) { Nav.open(Place.Options) } }
                    UpdateCard()
                    Shortcuts()
                }
            }
            val shelves = kept.value?.shelves.orEmpty()
            if (shelves.isEmpty()) item("wait") { Waiting(kept.failure) { scope.launch { kept.load { Core.homeFresh(true) } } } }
            else itemsIndexed(shelves, key = { place, shelf -> "$place:${shelf.kind}:${shelf.title}:${shelf.subject}" }, contentType = { _, shelf -> if (shelf.items.all { it.kind == ItemKind.SONG }) 0 else 1 }) { _, shelf ->
                Box(Modifier.animateItem(fadeInSpec = null)) { ShelfRow(titleOf(shelf), shelf.items, shelf.more) }
            }
        }
    }
}

private var pulled by mutableStateOf(false)

private fun titleOf(shelf: HomeShelf): String = when (shelf.kind) {
    HomeShelfKind.NEW_FROM_ARTISTS -> t("New from your artists")
    HomeShelfKind.RECENTLY_PLAYED -> t("Recently played")
    HomeShelfKind.LISTEN_AGAIN -> t("Listen again")
    HomeShelfKind.LIKED_LATELY -> t("Liked lately")
    HomeShelfKind.FORGOTTEN -> t("You haven't listened in a while")
    HomeShelfKind.YOUR_ARTISTS -> t("Your artists")
    HomeShelfKind.SAVED_ALBUMS -> t("Saved albums and playlists")
    HomeShelfKind.MIXES_FOR_YOU -> t("Mixes for you")
    HomeShelfKind.TOP_HITS -> t("Top hits")
    HomeShelfKind.SIMILAR -> t("Similar to: %@", shelf.subject.orEmpty())
    HomeShelfKind.LIVE -> t("Live performances")
    HomeShelfKind.COVERS -> t("Covers and remixes")
    HomeShelfKind.GENRE -> genreName(shelf.title)
    else -> shelf.title
}

/** The core names genres in English. */
private fun genreName(name: String): String = when (name) {
    "World pop" -> t("World pop"); "Rock" -> t("Rock"); "Hip-hop" -> t("Hip-hop"); "Electronic" -> t("Electronic"); "Alternative" -> t("Alternative")
    "Disco and funk" -> t("Disco and funk"); "Metal" -> t("Metal"); "R&B and soul" -> t("R&B and soul"); "Indie" -> t("Indie"); "K-pop" -> t("K-pop")
    "Jazz" -> t("Jazz"); "New classical" -> t("New classical")
    else -> name
}

/** The listener's own: a few places that are used every day, and pinned playlists. */
@Composable
private fun Shortcuts() {
    val pinned = Library.snapshot.playlists.filter { it.pinned }.take(6)
    LazyRow(contentPadding = PaddingValues(horizontal = SIDE), horizontalArrangement = Arrangement.spacedBy(9.dp)) {
        item { Shortcut(Signs.heart1, t("Liked Songs")) { Nav.open(Place.Liked) } }
        item { Shortcut(Signs.load1, t("Downloaded")) { Nav.open(Place.Downloaded) } }
        item { Shortcut(Signs.list, t("Playlists")) { Nav.open(Place.Playlists) } }
        items(pinned, key = { it.id }) { list -> Shortcut(null, list.name, list.items.firstOrNull()?.artworkUrl) { Nav.open(Place.Playlist(list.id)) } }
    }
}

@Composable
private fun Shortcut(sign: ImageVector?, text: String, cover: String? = null, onClick: () -> Unit) =
    Row(Modifier.height(44.dp).press(onClick = onClick).clip(CircleShape).background(Ink.plate).padding(start = if (sign == null) 5.dp else 15.dp, end = 17.dp), Arrangement.spacedBy(9.dp), Alignment.CenterVertically) {
        if (sign != null) Sign(sign, size = 19.dp) else Cover(cover.orEmpty(), 34.dp, shape = CircleShape)
        Words(text, Type.row, Modifier.widthIn(max = 180.dp))
    }

/** A new version of the app, said once and quietly above the page. */
@Composable
private fun UpdateCard() {
    val state = Updates.state
    if (Updates.hidden || state is Updates.State.None || state is Updates.State.Checking || (state is Updates.State.Failed && state.release == null)) return
    Box(Modifier.padding(start = SIDE, end = SIDE, bottom = 20.dp)) { UpdatePlate(closing = true) }
}

@Composable
fun UpdatePlate(closing: Boolean) {
    val state = Updates.state
    val release = when (state) { is Updates.State.Found -> state.release; is Updates.State.Loading -> state.release; is Updates.State.Installing -> state.release; is Updates.State.Failed -> state.release; else -> null } ?: return
    var open by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().glass(RoundedCornerShape(22.dp)).padding(18.dp), Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Words(t("Devil Music %@ is here", release.name), Type.shelf, lines = 2)
                val under = when (state) {
                    is Updates.State.Loading -> t("Downloading")
                    is Updates.State.Installing -> t("Installing")
                    is Updates.State.Failed -> state.message
                    else -> "%.1f MB".format(release.size / 1e6)
                }
                Words(under, Type.small, color = Ink.soft, lines = 2)
            }
            if (closing && state !is Updates.State.Loading) SignKey(Signs.close, t("Close"), size = 18.dp, color = Ink.faint) { Updates.hidden = true }
        }
        if (open && release.notes.isNotBlank()) Words(release.notes.replace(Regex("[#*`]"), "").replace(Regex("\\[([^]]+)]\\([^)]+\\)"), "$1").trim(), Type.small, color = Ink.soft, lines = 40)
        if (state is Updates.State.Loading) Box(Modifier.fillMaxWidth().height(4.dp).clip(CircleShape).background(Ink.chosen)) {
            Box(Modifier.fillMaxSize().graphicsLayer { scaleX = state.part; transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0f, 0.5f) }.background(Ink.white))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            when (state) {
                is Updates.State.Loading -> Capsule(t("Cancel")) { Updates.cancel() }
                is Updates.State.Installing -> Ring(null, size = 24.dp)
                else -> {
                    Capsule(t("Update"), main = true) { Updates.install(release) }
                    if (release.notes.isNotBlank()) Capsule(t("What's new")) { open = !open }
                }
            }
        }
    }
}

// endregion
// region Search

private object SearchKept { var text by mutableStateOf(""); var asked by mutableStateOf(""); var filter by mutableStateOf(SearchFilter.ALL); val found = Loaded<CatalogPage>(null); var shown = "" }

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SearchPageView() {
    val kept = SearchKept
    val focus = remember { FocusRequester() }
    val keyboard = LocalFocusManager.current
    var ideas by remember { mutableStateOf<List<String>>(emptyList()) }
    fun ask(text: String) { kept.text = text; kept.asked = text.trim(); ideas = emptyList(); keyboard.clearFocus() }
    LaunchedEffect(Nav.askSearch) { if (Nav.askSearch > 0) focus.requestFocus() }
    LaunchedEffect(kept.text) {
        val query = kept.text.trim()
        if (query.length < 2 || query == kept.asked) { ideas = emptyList(); return@LaunchedEffect }
        // One request for a pause in typing, not for a letter.
        delay(280)
        ideas = runCatching { Core.ideas(query) }.getOrDefault(emptyList()).take(8)
    }
    val key = "${kept.asked}|${kept.filter}"
    LaunchedEffect(key) {
        if (kept.asked.isEmpty() || kept.shown == key) return@LaunchedEffect
        kept.found.value = null; kept.found.busy = false
        kept.found.load { Core.find(kept.asked, kept.filter) }
        if (kept.found.value != null) kept.shown = key
    }
    val scope = rememberCoroutineScope()
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("head") { PageHead(t("Search")) }
        stickyHeader("field") {
            Row(Modifier.fillMaxWidth().padding(horizontal = SIDE, vertical = 6.dp).height(50.dp).glass(CircleShape, Ink.sheet).padding(start = 17.dp, end = 5.dp), Arrangement.spacedBy(11.dp), Alignment.CenterVertically) {
                Sign(Signs.search, size = 20.dp, color = Ink.soft)
                Box(Modifier.weight(1f), Alignment.CenterStart) {
                    if (kept.text.isEmpty()) Words(t("Artists, songs, albums"), Type.body, color = Ink.faint)
                    BasicTextField(kept.text, { kept.text = it; if (it.isEmpty()) kept.asked = "" }, Modifier.fillMaxWidth().focusRequester(focus), textStyle = Type.body, singleLine = true, cursorBrush = SolidColor(Ink.alive),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Search), keyboardActions = KeyboardActions(onSearch = { ask(kept.text) }))
                }
                if (kept.text.isNotEmpty()) SignKey(Signs.close, t("Clear"), size = 17.dp, place = 40.dp, color = Ink.soft) { kept.text = ""; kept.asked = "" }
            }
        }
        if (ideas.isNotEmpty()) {
            items(ideas, key = { "idea:$it" }) { idea ->
                Row(Modifier.fillMaxWidth().press(sink = 0.985f) { ask(idea) }.padding(horizontal = SIDE + 4.dp, vertical = 13.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Sign(Signs.search, size = 17.dp, color = Ink.faint); Words(idea, Type.body)
                }
            }
            return@LazyColumn
        }
        if (kept.asked.isEmpty()) {
            item("genres") { Words(t("Genres"), Type.shelf, Modifier.padding(start = SIDE, end = SIDE, top = 20.dp, bottom = 12.dp)) }
            items(Core.genres.chunked(2), key = { "genre:${it.first().id}" }) { pair ->
                Row(Modifier.fillMaxWidth().padding(horizontal = SIDE).padding(bottom = 10.dp), Arrangement.spacedBy(10.dp)) {
                    pair.forEach { genre -> GenreTile(genre, Modifier.weight(1f)) { Nav.open(Place.Page(genre.copy(title = genreName(genre.title)))) } }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
            return@LazyColumn
        }
        item("filters") {
            LazyRow(Modifier.padding(vertical = 8.dp), contentPadding = PaddingValues(horizontal = SIDE), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                items(listOf(SearchFilter.ALL to "All", SearchFilter.SONGS to "Songs", SearchFilter.ALBUMS to "Albums", SearchFilter.ARTISTS to "Artists")) { (filter, name) -> Chip(NAMES.getValue(name)(), kept.filter == filter) { kept.filter = filter } }
            }
        }
        val page = kept.found.value
        if (page == null) item("wait") { Waiting(kept.found.failure) { scope.launch { kept.found.load { Core.find(kept.asked, kept.filter) } } } }
        else if (page.shelves.isEmpty()) item("none") { Empty(Signs.search, t("Nothing found for \u201C%@\u201D.", kept.asked)) }
        else page.shelves.forEachIndexed { place, shelf -> rows("$place", shelf.title, shelf.items) }
    }
}

/** A genre: its name, and the cover of the song its mix grows from. */
@Composable
private fun GenreTile(genre: Track, modifier: Modifier, onClick: () -> Unit) =
    Row(modifier.height(58.dp).press(onClick = onClick).clip(RoundedCornerShape(14.dp)).background(Ink.plate), verticalAlignment = Alignment.CenterVertically) {
        Cover(genre.artworkUrl, 58.dp, shape = RoundedCornerShape(topStart = 14.dp, bottomStart = 14.dp))
        Words(genreName(genre.title), Type.row, Modifier.weight(1f).padding(start = 11.dp, end = 4.dp), lines = 2)
    }

private val NAMES: Map<String, () -> String> = mapOf("All" to { t("All") }, "Songs" to { t("Songs") }, "Albums" to { t("Albums") }, "Artists" to { t("Artists") })

private fun LazyListScope.rows(key: String, title: String, items: List<Track>, numbered: Boolean = false, playlist: String? = null) {
    if (title.isNotEmpty()) item("title:$key") { Words(title, Type.shelf, Modifier.padding(start = SIDE, end = SIDE, top = 18.dp, bottom = 6.dp)) }
    itemsIndexed(items, key = { place, item -> "$key:$place:${item.id}" }, contentType = { _, item -> item.kind == ItemKind.SONG }) { place, item ->
        Box(Modifier.padding(start = SIDE, end = 10.dp)) {
            if (item.kind == ItemKind.SONG) SongRow(item, number = if (numbered) place + 1 else null, onMenu = { Nav.menu = Menu(item, playlist) }) { Playback.play(items, item) }
            else PageRow(item) { Nav.open(Place.Page(item)) }
        }
    }
}

// endregion
// region Library

@Composable
fun LibraryPageView() {
    val own = Library.snapshot
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item { PageHead(t("Library")) { SignKey(Signs.gear, t("Settings")) { Nav.open(Place.Options) } } }
        item { Line(Signs.heart1, t("Liked Songs"), own.liked.size) { Nav.open(Place.Liked) } }
        item { Line(Signs.list, t("Playlists"), own.playlists.size + own.synced.size) { Nav.open(Place.Playlists) } }
        item { Line(Signs.disc, t("Albums"), own.collections.count { it.kind == ItemKind.ALBUM }) { Nav.open(Place.Saved(ItemKind.ALBUM)) } }
        item { Line(Signs.person, t("Artists"), own.collections.count { it.kind == ItemKind.ARTIST }) { Nav.open(Place.Saved(ItemKind.ARTIST)) } }
        item { Line(Signs.load1, t("Downloaded"), Downloads.saved.size, Downloads.active.isNotEmpty()) { Nav.open(Place.Downloaded) } }
        item { Line(Signs.clock, t("Recently Played"), own.recent.size) { Nav.open(Place.Recent) } }
        item { Line(Signs.stats, t("Your Stats"), 0) { Nav.open(Place.Stats) } }
        if (own.recent.isNotEmpty()) item { Column { Spacer(Modifier.height(26.dp)); ShelfRow(t("Recently Played"), own.recent.take(20), null) } }
    }
}

@Composable
fun Line(sign: ImageVector, text: String, count: Int = 0, busy: Boolean = false, value: String? = null, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().press(sink = 0.985f, onClick = onClick).padding(horizontal = SIDE).heightIn(min = 58.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Sign(sign, size = 23.dp)
        Words(text, Type.row.copy(fontSize = Type.shelf.fontSize * 0.88f), Modifier.weight(1f), lines = 2)
        if (busy) Ring(null, size = 16.dp)
        if (count > 0) Words("$count", Type.digits, color = Ink.faint)
        if (value != null) Words(value, Type.small, color = Ink.faint)
        Sign(Signs.right, size = 18.dp, color = Ink.faint)
    }

// endregion
// region Inner pages

@Composable
fun PlaceView(place: Place) = when (place) {
    is Place.Page -> CatalogView(place, place.item.title, place.item) { Core.page(place.item) }
    is Place.Link -> CatalogView(place, place.title, null) { Core.page(place.link) }
    is Place.Lookup -> LookupView(place)
    is Place.Playlist -> Library.playlist(place.id)?.let { SongsPage(it.name, it.items, Signs.list, t("This list is empty."), playlist = it) } ?: SongsPage("", emptyList(), Signs.list, t("This list no longer exists."))
    is Place.Synced -> Library.snapshot.synced.firstOrNull { it.id == place.id }.let { SongsPage(it?.name.orEmpty(), it?.items.orEmpty(), Signs.list, t("This list is empty.")) }
    is Place.Saved -> GridPage(if (place.kind == ItemKind.ARTIST) t("Artists") else t("Albums"), Library.snapshot.collections.filter { it.kind == place.kind || (place.kind == ItemKind.ALBUM && it.kind == ItemKind.PLAYLIST) })
    Place.Liked -> SongsPage(t("Liked Songs"), Library.snapshot.liked, Signs.heart1, t("Songs you like appear here. Tap the heart in the player or long-press a song."))
    Place.Recent -> SongsPage(t("Recently Played"), Library.snapshot.recent, Signs.clock, t("Songs you play appear here."))
    Place.Downloaded -> SongsPage(t("Downloaded"), Downloads.saved.map { it.item }, Signs.load1, t("Songs you save appear here and play without the internet."))
    Place.Playlists -> PlaylistsPage()
    Place.Stats -> StatsPage()
    Place.Options -> OptionsPage()
}

@Composable
fun BackRow(title: String, keys: @Composable () -> Unit = {}) =
    Row(Modifier.fillMaxWidth().height(54.dp).padding(horizontal = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        SignKey(Signs.left, t("Back")) { Nav.back() }
        Words(title, Type.shelf, Modifier.weight(1f).padding(horizontal = 6.dp))
        keys()
    }

/** A page with a face: above its list on a narrow screen, beside it on a wide one. */
@Composable
private fun FacePage(bar: @Composable () -> Unit, face: (@Composable () -> Unit)?, list: LazyListScope.() -> Unit) = BoxWithConstraints(Modifier.fillMaxSize()) {
    val side = max(maxWidth * 0.36f, 400.dp)
    if (face != null && maxWidth >= WIDE) Row(Modifier.fillMaxSize()) {
        Column(Modifier.width(side).verticalScroll(rememberScrollState()).padding(pagePadding())) { bar(); Spacer(Modifier.height(28.dp)); face() }
        LazyColumn(Modifier.weight(1f), contentPadding = pagePadding(20.dp), content = list)
    } else LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { bar() }
        if (face != null) item("hero") { face() }
        list()
    }
}

/** From this width on, a page has room for two columns. */
val WIDE = 900.dp

@Composable
private fun Hero(title: String, under: String, cover: String?, round: Boolean, sign: ImageVector, songs: List<Track>) =
    Column(Modifier.fillMaxWidth().padding(horizontal = SIDE, vertical = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        if (cover != null) Cover(cover, 216.dp, shape = if (round) CircleShape else RoundedCornerShape(20.dp), sign = sign)
        else Box(Modifier.size(132.dp).clip(RoundedCornerShape(30.dp)).background(Ink.plate), Alignment.Center) { Sign(sign, size = 52.dp) }
        Spacer(Modifier.height(20.dp))
        Words(title, Type.title, lines = 2, align = TextAlign.Center)
        if (under.isNotEmpty()) Words(under, Type.small, Modifier.padding(top = 4.dp), Ink.faint, 2, TextAlign.Center)
        if (songs.any { it.isPlayable }) Row(Modifier.padding(top = 18.dp, bottom = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Capsule(t("Play"), sign = Signs.play, main = true) { Playback.play(songs, false) }
            Capsule(t("Shuffle"), sign = Signs.shuffle) { Playback.play(songs, true) }
            SaveAll(songs)
        }
    }

@Composable
private fun SaveAll(songs: List<Track>) {
    val can = songs.filter { it.isStreamable }
    if (can.isEmpty()) return
    val here = can.count { Downloads.isSaved(it.id) }
    val going = can.count { it.id in Downloads.active }
    Box(Modifier.size(46.dp).press(sink = 0.9f) { if (going == 0) can.forEach(Downloads::save) }.clip(CircleShape).background(Ink.chosen), Alignment.Center) {
        when { going > 0 -> Ring(here.toFloat() / can.size, size = 22.dp); here == can.size -> Sign(Signs.done1, size = 21.dp); else -> Sign(Signs.load0, size = 21.dp) }
    }
}

@Composable
private fun CatalogView(place: Any, title: String, item: Track?, ask: suspend () -> CatalogPage) {
    val kept = remember(place) { opened.get(place) ?: Loaded<CatalogPage>(null).also { opened.put(place, it) } }
    val scope = rememberCoroutineScope()
    LaunchedEffect(place) { if (kept.value == null) kept.load(ask) }
    val page = kept.value
    val cover = page?.artworkUrl ?: item?.artworkUrl
    val shelves = page?.shelves.orEmpty().map { shelf -> shelf.copy(items = shelf.items.map { if (it.kind == ItemKind.SONG) it.withArtwork(cover) else it }) }
    val songs = (shelves.firstOrNull { it.songsOnly } ?: shelves.firstOrNull())?.items.orEmpty().filter { it.isPlayable }
    val savable = item?.takeIf { it.kind in listOf(ItemKind.ALBUM, ItemKind.ARTIST, ItemKind.PLAYLIST) && (it.id.startsWith("MPRE") || it.id.startsWith("UC") || it.id.startsWith("VL")) }?.withArtwork(page?.artworkUrl)
    FacePage(
        bar = {
            BackRow(if (item == null) title else "") {
                if (savable != null) SignKey(if (Library.isSaved(savable)) Signs.done1 else Signs.plus, if (Library.isSaved(savable)) t("Remove from Library") else t("Add to Library")) { Library.toggleSaved(savable) }
                if (item != null) SignKey(Signs.more, t("More")) { Nav.menu = Menu(savable ?: item) }
            }
        },
        face = item?.let { { Hero(title, it.subtitle, cover.orEmpty(), it.kind == ItemKind.ARTIST, if (it.kind == ItemKind.ARTIST) Signs.person else Signs.disc, songs) } },
    ) {
        if (page == null) item("wait") { Waiting(kept.failure) { scope.launch { kept.load(ask) } } }
        shelves.forEachIndexed { index, shelf ->
            if (shelf.songsOnly) rows("$index", shelf.title, shelf.items, numbered = item?.kind == ItemKind.ALBUM && shelf.title.isEmpty())
            else item("shelf:$index") { Box(Modifier.padding(top = 26.dp)) { ShelfRow(shelf.title, shelf.items, shelf.more, shelf.strapline) } }
        }
    }
}

@Composable
private fun LookupView(place: Place.Lookup) {
    val found = remember(place) { Loaded<Track>(null) }
    val scope = rememberCoroutineScope()
    suspend fun look() = found.load {
        val page = Core.find(place.query, if (place.kind == ItemKind.ARTIST) SearchFilter.ARTISTS else SearchFilter.ALBUMS)
        page.shelves.flatMap { it.items }.firstOrNull { it.kind == place.kind } ?: throw CoreException.Failed(t("Nothing found for \u201C%@\u201D.", place.title))
    }
    LaunchedEffect(place) { if (found.value == null) look() }
    val item = found.value
    if (item != null) CatalogView(item, item.title, item) { Core.page(item) }
    else Column(Modifier.padding(pagePadding())) { BackRow(place.title); Waiting(found.failure) { scope.launch { look() } } }
}

@Composable
private fun SongsPage(title: String, songs: List<Track>, sign: ImageVector, empty: String, playlist: Playlist? = null) {
    var naming by remember { mutableStateOf(false) }
    FacePage(
        bar = {
            BackRow("") {
                if (playlist != null) {
                    SignKey(if (playlist.pinned) Signs.heart1 else Signs.heart0, if (playlist.pinned) t("Unpin") else t("Pin")) { Library.pin(playlist.id, !playlist.pinned) }
                    SignKey(Signs.pen, t("Rename")) { naming = true }
                    SignKey(Signs.trash, t("Delete")) { Ask.open(t("Delete this playlist?"), playlist.name, t("Delete")) { Library.delete(playlist.id); Nav.back() } }
                }
            }
        },
        face = { Hero(title, if (songs.isEmpty()) "" else t("Songs: %lld", songs.size), playlist?.items?.firstOrNull()?.artworkUrl, false, sign, songs) },
    ) {
        if (songs.isEmpty()) item("empty") { Empty(sign, empty) } else rows("songs", "", songs, playlist = playlist?.id)
    }
    if (naming && playlist != null) NameSheet(t("Rename"), playlist.name, { naming = false }) { Library.rename(playlist.id, it) }
}

@Composable
private fun GridPage(title: String, items: List<Track>) =
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { BackRow(title) }
        if (items.isEmpty()) item("empty") { Empty(Signs.disc, t("Nothing here yet.")) }
        items(items, key = { it.id }) { item -> Box(Modifier.padding(horizontal = SIDE)) { PageRow(item) { Nav.open(Place.Page(item)) } } }
    }

@Composable
private fun PlaylistsPage() {
    var naming by remember { mutableStateOf(false) }
    val own = Library.snapshot
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { BackRow(t("Playlists")) { SignKey(Signs.plus, t("New Playlist")) { naming = true } } }
        if (own.playlists.isEmpty() && own.synced.isEmpty()) item("empty") { Empty(Signs.list, t("Your playlists appear here.")) }
        items(own.playlists.sortedByDescending { it.pinned }, key = { it.id }) { list -> ListRow(list.name, list.items) { Nav.open(Place.Playlist(list.id)) } }
        items(own.synced, key = { "synced:${it.id}" }) { list -> ListRow(list.name, list.items) { Nav.open(Place.Synced(list.id)) } }
    }
    if (naming) NameSheet(t("New Playlist"), "", { naming = false }) { Library.make(it, emptyList()) }
}

@Composable
fun ListRow(name: String, songs: List<Track>, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().press(sink = 0.985f, onClick = onClick).padding(horizontal = SIDE, vertical = 6.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
        Cover(songs.firstOrNull()?.artworkUrl.orEmpty(), 54.dp, shape = RoundedCornerShape(10.dp), sign = Signs.list)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) { Words(name, Type.row); Words(t("Songs: %lld", songs.size), Type.small, color = Ink.faint) }
    }

@Composable
private fun StatsPage() {
    var period by rememberSaveable { mutableStateOf(StatsPeriod.WEEK) }
    var stats by remember { mutableStateOf<ListeningStats?>(null) }
    LaunchedEffect(period) {
        val offset = java.util.TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 60000
        stats = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { runCatching { listeningStats(period, 0u, offset) }.getOrNull() }
    }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { BackRow(t("Your Stats")) }
        item("period") {
            Row(Modifier.padding(horizontal = SIDE, vertical = 6.dp), Arrangement.spacedBy(8.dp)) {
                Chip(t("Week"), period == StatsPeriod.WEEK) { period = StatsPeriod.WEEK }
                Chip(t("Month"), period == StatsPeriod.MONTH) { period = StatsPeriod.MONTH }
                Chip(t("Year"), period == StatsPeriod.YEAR) { period = StatsPeriod.YEAR }
            }
        }
        val now = stats ?: return@LazyColumn
        if (now.plays == 0u) { item("empty") { Empty(Signs.stats, t("Listen to some music, and your statistics appear here.")) }; return@LazyColumn }
        item("minutes") {
            Column(Modifier.padding(horizontal = SIDE, vertical = 14.dp)) {
                Words("${now.minutes}", Type.page.copy(fontSize = Type.page.fontSize * 2, lineHeight = Type.page.lineHeight * 1.9))
                Words(t("minutes, %lld plays", now.plays.toLong()), Type.body, color = Ink.soft)
                val most = now.days.maxOfOrNull { it.seconds } ?: 0.0
                if (most > 0) Row(Modifier.fillMaxWidth().height(96.dp).padding(top = 20.dp), Arrangement.spacedBy(if (now.days.size > 12) 3.dp else 8.dp), Alignment.Bottom) {
                    for (day in now.days) Box(Modifier.weight(1f).height((76 * (day.seconds / most)).dp.coerceAtLeast(3.dp)).clip(RoundedCornerShape(5.dp)).background(if (day.seconds == most) Ink.alive else Ink.chosen))
                }
            }
        }
        rows("songs", t("Songs"), now.songs.map { it.item })
        item("artists") { Words(t("Artists"), Type.shelf, Modifier.padding(start = SIDE, top = 22.dp, bottom = 6.dp)) }
        items(now.artists, key = { "artist:${it.name}" }) { artist ->
            Row(Modifier.fillMaxWidth().press(sink = 0.985f) { Nav.open(Place.Lookup(ItemKind.ARTIST, artist.name, artist.name)) }.padding(horizontal = SIDE).height(48.dp), verticalAlignment = Alignment.CenterVertically) {
                Words(artist.name, Type.row, Modifier.weight(1f)); Words(t("%lld min", (artist.seconds / 60).toLong()), Type.digits, color = Ink.faint)
            }
        }
    }
}

// endregion
