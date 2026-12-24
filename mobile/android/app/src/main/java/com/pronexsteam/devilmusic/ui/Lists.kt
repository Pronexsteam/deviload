package com.pronexsteam.devilmusic.ui

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t

/** A playlist's face: four covers when it has four different ones, otherwise the first. */
@Composable
fun Collage(songs: List<Track>, side: Dp, modifier: Modifier = Modifier, round: Dp = 10.dp) {
    val faces = remember(songs) { songs.asSequence().map { it.picture }.filter { it.isNotEmpty() }.distinct().take(4).toList() }
    if (faces.size < 4) return Cover(faces.firstOrNull().orEmpty(), side, modifier, RoundedCornerShape(round), Signs.list)
    Column(modifier.size(side).clip(RoundedCornerShape(round))) {
        for (row in faces.chunked(2)) Row { for (face in row) Cover(face, side / 2, shape = RoundedCornerShape(0.dp)) }
    }
}

// region Playlists

private object Opened { var folders by mutableStateOf<Set<String>>(emptySet()) }

@Composable
fun PlaylistsPage() {
    var naming by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf<String?>(null) }
    val own = Library.snapshot
    val (folders, loose) = remember(own) { Library.groups() }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") {
            BackRow(t("Playlists")) {
                if (own.playlists.size > 1) SignKey(Signs.sort, t("Reorder")) { Nav.open(Place.Order(null)) }
                SignKey(Signs.plus, t("New Playlist")) { naming = true }
            }
        }
        if (own.playlists.isEmpty() && own.synced.isEmpty()) item("empty") { Empty(Signs.list, t("Your playlists appear here.")) }
        for (folder in folders) {
            val key = folder.name.lowercase()
            val open = key in Opened.folders
            item("folder:$key") {
                val turn by animateFloatAsState(if (open) 90f else 0f, tween(200), label = "turn")
                Row(Modifier.animateItem().fillMaxWidth().press(sink = 0.985f, onLong = { renaming = folder.name }) { Opened.folders = if (open) Opened.folders - key else Opened.folders + key }.padding(horizontal = SIDE, vertical = 6.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(54.dp).clip(RoundedCornerShape(10.dp)).background(Ink.plate), Alignment.Center) { Sign(Signs.folder, size = 25.dp, color = Ink.soft) }
                    Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) { Words(folder.name, Type.row); Words(t("Playlists: %lld", folder.lists.size.toLong()), Type.small, color = Ink.faint) }
                    Sign(Signs.right, Modifier.graphicsLayer { rotationZ = turn }, 18.dp, Ink.faint)
                }
            }
            if (open) items(folder.lists, key = { it.id }) { list -> Box(Modifier.animateItem().padding(start = 26.dp)) { OwnList(list) } }
        }
        items(loose, key = { it.id }) { list -> Box(Modifier.animateItem()) { OwnList(list) } }
        for (source in listOf("youtube", "spotify", "")) {
            val lists = own.synced.filter { val kind = it.source.lowercase(); if (source.isEmpty()) "youtube" !in kind && "spotify" !in kind else source in kind }
            if (lists.isEmpty()) continue
            if (source.isNotEmpty()) item("from:$source") { Words(if (source == "spotify") t("From Spotify") else t("From YouTube Music"), Type.shelf, Modifier.padding(start = SIDE, top = 22.dp, bottom = 6.dp)) }
            items(lists, key = { "synced:${it.id}" }) { list -> ListRow(list.name, list.items) { Nav.open(Place.Synced(list.id)) } }
        }
    }
    if (naming) NameSheet(t("New Playlist"), "", { naming = false }) { Library.make(it, emptyList()) }
    renaming?.let { name -> FolderSheet(name) { renaming = null } }
}

@Composable
private fun OwnList(list: Playlist) = ListRow(list.name, list.items, list.pinned, { Nav.list = list.id }) { Nav.open(Place.Playlist(list.id)) }

@Composable
fun ListRow(name: String, songs: List<Track>, pinned: Boolean = false, onLong: (() -> Unit)? = null, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().press(sink = 0.985f, onLong = onLong, onClick = onClick).padding(horizontal = SIDE, vertical = 6.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
        Collage(songs, 54.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) { Words(name, Type.row); Words(t("Songs: %lld", songs.size), Type.small, color = Ink.faint) }
        if (pinned) Sign(Signs.pin, size = 15.dp, color = Ink.faint)
        if (onLong != null) SignKey(Signs.more, t("More"), size = 20.dp, place = 36.dp, color = Ink.faint, onClick = onLong)
    }

@Composable
private fun FolderSheet(name: String, close: () -> Unit) {
    var naming by remember { mutableStateOf(false) }
    if (naming) return NameSheet(t("Rename Folder"), name, close) { Library.renameFolder(name, it) }
    Sheet(close) {
        Words(name, Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
        Deed(Signs.pen, t("Rename Folder")) { naming = true }
        // The playlists stay; only the folder around them goes.
        Deed(Signs.close, t("Remove Folder")) { close(); Library.dropFolder(name) }
    }
}

/** A playlist's own menu. */
@Composable
fun ListMenu(id: String) {
    val list = Library.playlist(id) ?: return
    var naming by remember { mutableStateOf(false) }
    var filing by remember { mutableStateOf(false) }
    fun close() { Nav.list = null }
    if (naming) { Words(t("Rename"), Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp)); return NameField(list.name, t("Done")) { Library.rename(id, it); close() } }
    if (filing) {
        Words(t("Move to Folder"), Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
        val folders = Library.groups().first.map { it.name }
        if (folders.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 6.dp), Arrangement.spacedBy(8.dp)) { for (name in folders) Chip(name, name.equals(list.folder, true)) { Library.file(id, name); close() } }
        NameField("", t("New Folder"), t("Folder")) { Library.file(id, it); close() }
        return
    }
    Row(Modifier.padding(horizontal = 24.dp, vertical = 10.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Collage(list.items, 54.dp)
        Column(Modifier.weight(1f)) { Words(list.name, Type.shelf); Words(t("Songs: %lld", list.items.size), Type.small, color = Ink.soft) }
    }
    if (list.items.any { it.isPlayable }) {
        Deed(Signs.play, t("Play")) { close(); Playback.play(list.items, false) }
        Deed(Signs.shuffle, t("Shuffle")) { close(); Playback.play(list.items, true) }
    }
    Deed(Signs.pin, if (list.pinned) t("Unpin") else t("Pin")) { close(); Library.pin(id, !list.pinned) }
    Deed(Signs.pen, t("Rename")) { naming = true }
    if (list.items.size > 1) Deed(Signs.sort, t("Reorder")) { close(); Nav.open(Place.Order(id)) }
    Deed(Signs.folder, t("Move to Folder")) { filing = true }
    if (!list.folder.isNullOrBlank()) Deed(Signs.close, t("Remove from Folder")) { close(); Library.file(id, null) }
    Deed(Signs.trash, t("Delete")) {
        close()
        Ask.open(t("Delete this playlist?"), list.name, t("Delete")) { if ((Nav.stack.lastOrNull()?.place as? Place.Playlist)?.id == id) Nav.back(); Library.delete(id) }
    }
}

// endregion
// region Order

private val HIGH = 60.dp

/** The songs of a playlist, or the playlists, to be moved by their handles. */
@Composable
fun OrderPage(playlist: String?) {
    class Moved(val id: String, val name: String, val under: String, val songs: List<Track>)
    val first = remember(playlist) {
        if (playlist == null) Library.snapshot.playlists.map { Moved(it.id, it.name, t("Songs: %lld", it.items.size), it.items) }
        else Library.playlist(playlist)?.items.orEmpty().map { Moved(it.id, it.title, it.artistLine, listOf(it)) }
    }
    var rows by remember(playlist) { mutableStateOf(first) }
    var dragged by remember { mutableIntStateOf(-1) }
    var shift by remember { mutableFloatStateOf(0f) }
    val high = with(LocalDensity.current) { HIGH.toPx() }
    val haptic = LocalHapticFeedback.current
    fun keep() { dragged = -1; shift = 0f; val ids = rows.map { it.id }; if (playlist == null) Library.orderLists(ids) else Library.order(playlist, ids) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { BackRow(t("Reorder")) { Box(Modifier.padding(end = 10.dp)) { Chip(t("Done"), true) { Nav.back() } } } }
        itemsIndexed(rows, key = { _, row -> row.id }) { place, row ->
            val here by rememberUpdatedState(place)
            val mine = place == dragged
            Row((if (mine) Modifier.zIndex(1f).graphicsLayer { translationY = shift }.clip(RoundedCornerShape(14.dp)).background(Ink.sheet) else Modifier.animateItem()).fillMaxWidth().height(HIGH).padding(start = SIDE, end = 10.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
                Collage(row.songs, 46.dp, round = 8.dp)
                Column(Modifier.weight(1f)) { Words(row.name, Type.row); Words(row.under, Type.small, color = Ink.faint) }
                Handle({ dragged = here; shift = 0f; haptic.performHapticFeedback(HapticFeedbackType.LongPress) }, ::keep) { delta ->
                    shift += delta
                    fun swap(way: Int) { rows = rows.toMutableList().apply { add(dragged + way, removeAt(dragged)) }; dragged += way; shift -= way * high }
                    while (shift > high / 2 && dragged in 0 until rows.lastIndex) swap(1)
                    while (shift < -high / 2 && dragged > 0) swap(-1)
                }
            }
        }
    }
}

/** Two short lines to hold a row by. */
@Composable
fun Handle(onStart: () -> Unit, onEnd: () -> Unit, onMove: (Float) -> Unit) {
    val start by rememberUpdatedState(onStart); val end by rememberUpdatedState(onEnd); val move by rememberUpdatedState(onMove)
    Box(Modifier.size(44.dp).semantics { contentDescription = t("Move") }.pointerInput(Unit) { detectVerticalDragGestures({ start() }, { end() }, { end() }) { change, delta -> change.consume(); move(delta) } }, Alignment.Center) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { repeat(2) { Box(Modifier.width(17.dp).height(1.8.dp).clip(CircleShape).background(Ink.faint)) } }
    }
}

// endregion
// region Own files

/** The listener's own files: added from the phone's files, played as they are. */
@Composable
fun LocalPage() {
    val open = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { LocalFiles.add(it) }
    val songs = LocalFiles.songs
    val items = remember(songs) { songs.map { it.item } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item("bar") { BackRow(t("On This Phone")) { SignKey(Signs.plus, t("Add Files")) { open.launch(LocalFiles.TYPES) } } }
        item("about") {
            Column(Modifier.padding(horizontal = SIDE, vertical = 6.dp), Arrangement.spacedBy(14.dp)) {
                Words(t("FLAC, WAV, MP3, M4A, OGG and Opus. The files are copied into Devil Music, play without loss and never leave this phone."), Type.small, color = Ink.faint, lines = 4)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (items.isNotEmpty()) { Capsule(t("Play"), sign = Signs.play, main = true) { Playback.play(items, false) }; Capsule(t("Shuffle"), sign = Signs.shuffle) { Playback.play(items, true) } }
                    else Capsule(t("Add Files"), sign = Signs.plus, main = true) { open.launch(LocalFiles.TYPES) }
                }
                if (LocalFiles.adding > 0) Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) { Ring(null); Words(t("Adding files\u2026"), Type.small, color = Ink.soft) }
            }
        }
        items(items, key = { it.id }) { item -> Box(Modifier.animateItem().padding(start = SIDE, end = 10.dp)) { SongRow(item, mark = LocalFiles.song(item.id)?.format) { Playback.play(items, item) } } }
    }
}

// endregion
