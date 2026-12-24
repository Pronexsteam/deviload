package com.pronexsteam.devilmusic.ui

import android.content.Context
import android.content.Intent
import android.media.MediaRouter2
import android.net.Uri
import android.os.Build
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.BuildConfig
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.data.PythonEngine
import com.pronexsteam.devilmusic.data.Settings
import com.pronexsteam.devilmusic.player.EqualizerState
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import com.pronexsteam.devilmusic.update.Updates
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

/** A question before something is lost. */
object Ask {
    class Question(val title: String, val text: String, val yes: String, val act: () -> Unit)
    var now by mutableStateOf<Question?>(null)
    fun open(title: String, text: String, yes: String, act: () -> Unit) { now = Question(title, text, yes, act) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Sheet(onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) =
    ModalBottomSheet(onClose, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), shape = RoundedCornerShape(topStart = 28.dp, topEnd = 28.dp), containerColor = Ink.sheet, contentColor = Ink.white, scrimColor = Color(0x99000000),
        dragHandle = { Box(Modifier.padding(top = 10.dp, bottom = 6.dp).size(36.dp, 4.dp).clip(CircleShape).background(Ink.chosen)) }) { Column(Modifier.fillMaxWidth().imePadding().navigationBarsPadding().padding(bottom = 10.dp), content = content) }

/** Every sheet of the app, over the pages and the player. */
@Composable
fun Sheets() {
    Nav.menu?.let { menu -> Sheet({ Nav.menu = null }) { MenuOf(menu) } }
    Nav.picking?.let { songs -> Sheet({ Nav.picking = null }) { Picking(songs) } }
    Nav.job?.let { id -> Sheet({ Nav.job = null }) { JobMenu(id) } }
    Nav.list?.let { id -> Sheet({ Nav.list = null }) { ListMenu(id) } }
    if (Nav.sound) Sheet({ Nav.sound = false }) { SoundPage() }
    if (Nav.looks) Sheet({ Nav.looks = false }) { LooksPage() }
    Nav.card?.let { line -> Sheet({ Nav.card = null }) { CardPage(line) } }
    Ask.now?.let { question ->
        Sheet({ Ask.now = null }) {
            Column(Modifier.padding(horizontal = 24.dp, vertical = 10.dp), Arrangement.spacedBy(6.dp)) {
                Words(question.title, Type.title, lines = 3)
                if (question.text.isNotEmpty()) Words(question.text, Type.body, color = Ink.soft, lines = 4)
                Row(Modifier.padding(top = 16.dp), Arrangement.spacedBy(10.dp)) {
                    Capsule(question.yes, Modifier.weight(1f), main = true) { Ask.now = null; question.act() }
                    Capsule(t("Cancel"), Modifier.weight(1f)) { Ask.now = null }
                }
            }
        }
    }
}

// region Menu

@Composable
private fun MenuOf(menu: Menu) {
    val item = menu.item
    val context = LocalContext.current
    fun close() { Nav.menu = null }
    Row(Modifier.padding(horizontal = 24.dp, vertical = 10.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Cover(item.picture, 54.dp, shape = if (item.kind == ItemKind.ARTIST) CircleShape else RoundedCornerShape(10.dp))
        Column(Modifier.weight(1f)) { Words(item.title, Type.shelf); Words(if (item.kind == ItemKind.SONG) item.artistLine else item.kindName, Type.small, color = Ink.soft) }
    }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        if (item.isPlayable) {
            Deed(Signs.after, t("Play Next")) { close(); Playback.playNext(item) }
            Deed(Signs.list, t("Add to Queue")) { close(); Playback.addToQueue(item) }
        }
        if (item.isStreamable) {
            val liked = Library.isLiked(item)
            Deed(if (liked) Signs.heart1 else Signs.heart0, if (liked) t("Remove from Liked") else t("Like"), if (liked) Ink.alive else Ink.white) { close(); Library.toggleLike(item) }
            Deed(Signs.plus, t("Add to Playlist\u2026")) { close(); Nav.picking = listOf(item) }
            menu.playlist?.let { list -> Deed(Signs.close, t("Remove from Playlist")) { close(); Library.remove(item.id, list) } }
            when {
                Downloads.isSaved(item.id) -> Deed(Signs.trash, t("Remove Download")) { close(); Downloads.delete(item.id) }
                item.id in Downloads.active -> Deed(Signs.close, t("Cancel Download")) { close(); Downloads.delete(item.id) }
                else -> Deed(Signs.load0, t("Download")) { close(); Downloads.save(item) }
            }
            Deed(Signs.wave, t("Start a Mix")) { close(); Nav.open(Place.Page(item)) }
        }
        if (item.isLocal) {
            Deed(Signs.plus, t("Add to Playlist\u2026")) { close(); Nav.picking = listOf(item) }
            menu.playlist?.let { list -> Deed(Signs.close, t("Remove from Playlist")) { close(); Library.remove(item.id, list) } }
            if (LocalFiles.song(item.id) != null) Deed(Signs.trash, t("Delete from This Phone")) { close(); Ask.open(t("Delete from This Phone"), item.title, t("Delete")) { LocalFiles.delete(item.id) } }
        }
        if (item.kind == ItemKind.ALBUM || item.kind == ItemKind.ARTIST || item.kind == ItemKind.PLAYLIST) {
            val saved = Library.isSaved(item)
            Deed(if (saved) Signs.done1 else Signs.plus, if (saved) t("Remove from Library") else t("Add to Library")) { close(); Library.toggleSaved(item) }
        }
        if (item.kind == ItemKind.SONG && !item.isLocal) {
            item.artists.firstOrNull()?.let { artist -> Deed(Signs.person, t("Go to Artist")) { close(); Nav.open(Place.Lookup(ItemKind.ARTIST, artist, artist)) } }
            item.albumName?.let { album -> Deed(Signs.disc, t("Go to Album")) { close(); Nav.open(Place.Lookup(ItemKind.ALBUM, "${item.artists.firstOrNull().orEmpty()} $album".trim(), album)) } }
        }
        item.shareUrl?.let { link ->
            Deed(Signs.link, t("Share")) {
                close()
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, link), null))
            }
        }
    }
}

@Composable
fun Deed(sign: ImageVector, text: String, color: Color = Ink.white, onClick: () -> Unit) =
    Row(Modifier.fillMaxWidth().press(sink = 0.985f, onClick = onClick).padding(horizontal = 26.dp).height(52.dp), Arrangement.spacedBy(18.dp), Alignment.CenterVertically) {
        Sign(sign, size = 21.dp, color = color); Words(text, Type.body)
    }

@Composable
private fun Picking(songs: List<Track>) {
    var naming by remember { mutableStateOf(false) }
    Words(t("Add to Playlist"), Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
    if (naming) { NameField("", t("Create")) { Library.make(it, songs); Nav.picking = null }; return }
    Deed(Signs.plus, t("New Playlist")) { naming = true }
    LazyColumn(Modifier.heightIn(max = 460.dp)) {
        items(Library.snapshot.playlists.size) { place ->
            val list = Library.snapshot.playlists[place]
            ListRow(list.name, list.items) { Library.add(songs, list.id); Nav.picking = null; Library.message = t("Added to \u201C%@\u201D", list.name) }
        }
    }
}

@Composable
fun NameSheet(title: String, first: String, onClose: () -> Unit, onDone: (String) -> Unit) = Sheet(onClose) {
    Words(title, Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
    NameField(first, t("Done")) { onDone(it); onClose() }
}

@Composable
fun NameField(first: String, yes: String, about: String = t("Name"), onDone: (String) -> Unit) {
    var text by remember { mutableStateOf(TextFieldValue(first, TextRange(0, first.length))) }
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { delay(120); focus.requestFocus() }
    fun done() { text.text.trim().takeIf { it.isNotEmpty() }?.let(onDone) }
    Column(Modifier.padding(horizontal = 24.dp, vertical = 8.dp), Arrangement.spacedBy(16.dp)) {
        Box(Modifier.fillMaxWidth().height(52.dp).clip(RoundedCornerShape(16.dp)).background(Ink.plate).padding(horizontal = 16.dp), Alignment.CenterStart) {
            if (text.text.isEmpty()) Words(about, Type.body, color = Ink.faint)
            BasicTextField(text, { if (it.text.length <= 120) text = it }, Modifier.fillMaxWidth().focusRequester(focus), textStyle = Type.body, singleLine = true, cursorBrush = SolidColor(Ink.alive),
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { done() }))
        }
        Capsule(yes, Modifier.fillMaxWidth(), main = true, enabled = text.text.isNotBlank()) { done() }
    }
}

@Composable
fun DownloadKey(song: Track) {
    val part = Downloads.active[song.id]
    if (part != null) Box(Modifier.size(46.dp).press(sink = 0.86f) { Downloads.delete(song.id) }.semantics { contentDescription = t("Cancel Download") }, Alignment.Center) { Ring(part.takeIf { it > 0f }, size = 21.dp) }
    else if (Downloads.isSaved(song.id)) SignKey(Signs.done1, t("Remove Download"), size = 23.dp) { Ask.open(t("Remove Download"), song.title, t("Remove")) { Downloads.delete(song.id) } }
    else SignKey(Signs.load0, t("Download"), size = 23.dp, enabled = song.isStreamable) { Downloads.save(song) }
}

// endregion
// region Sound

/** A line with a round end to hold. */
@Composable
fun Rail(value: Float, label: String, modifier: Modifier = Modifier, middle: Boolean = false, onChange: (Float) -> Unit) {
    val change by rememberUpdatedState(onChange)
    Canvas(modifier.height(36.dp).semantics { contentDescription = label; progressBarRangeInfo = ProgressBarRangeInfo(value, 0f..1f); setProgress { change(it.coerceIn(0f, 1f)); true } }
        .pointerInput(Unit) {
            awaitEachGesture {
                val edge = 9.dp.toPx()
                fun at(x: Float) = ((x - edge) / (size.width - edge * 2)).coerceIn(0f, 1f)
                val down = awaitFirstDown(); down.consume(); change(at(down.position.x))
                horizontalDrag(down.id) { it.consume(); change(at(it.position.x)) }
            }
        }) {
        val edge = 9.dp.toPx(); val y = size.height / 2; val x = edge + (size.width - edge * 2) * value.coerceIn(0f, 1f)
        val from = if (middle) size.width / 2 else edge
        drawLine(Ink.chosen, Offset(edge, y), Offset(size.width - edge, y), 4.dp.toPx(), StrokeCap.Round)
        if (abs(x - from) > 1f) drawLine(Ink.white, Offset(from, y), Offset(x, y), 4.dp.toPx(), StrokeCap.Round)
        drawCircle(Ink.white, edge, Offset(x, y))
    }
}

@Composable
fun Switch(on: Boolean, label: String, onChange: (Boolean) -> Unit) {
    val part by animateFloatAsState(if (on) 1f else 0f, tween(170), label = "switch")
    Canvas(Modifier.size(50.dp, 30.dp).semantics { contentDescription = label; role = Role.Switch; toggleableState = ToggleableState(on) }.press(sink = 0.94f) { onChange(!on) }) {
        val high = size.height
        drawLine(androidx.compose.ui.graphics.lerp(Color(0xFF3A373E), Ink.white, part), Offset(high / 2, high / 2), Offset(size.width - high / 2, high / 2), high, StrokeCap.Round)
        drawCircle(androidx.compose.ui.graphics.lerp(Ink.white, Ink.night, part), high * 0.38f, Offset(mix(high / 2, size.width - high / 2, part), high / 2))
    }
}

@Composable
private fun SwitchRow(text: String, under: String?, on: Boolean, onChange: (Boolean) -> Unit) =
    Row(Modifier.fillMaxWidth().press(sink = 0.99f) { onChange(!on) }.padding(vertical = 9.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { Words(text, Type.row, lines = 2); if (under != null) Words(under, Type.small, color = Ink.faint, lines = 4) }
        Switch(on, text, onChange)
    }

@Composable
fun Head(text: String, value: String? = null) =
    Row(Modifier.fillMaxWidth().padding(top = 22.dp, bottom = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Words(text, Type.shelf, Modifier.weight(1f)); if (value != null) Words(value, Type.digits, color = Ink.soft)
    }

private fun speedText(rate: Double) = "%.2f".format(java.util.Locale.ROOT, rate).trimEnd('0').trimEnd('.') + "\u00D7"
private fun hertzText(hertz: Double) = if (hertz >= 1000) (hertz / 1000).let { if (it % 1.0 == 0.0) "%.0fk" else "%.1fk" }.format(java.util.Locale.ROOT, hertz / 1000) else "%.0f".format(java.util.Locale.ROOT, hertz)

@Composable
private fun SoundPage() {
    val presets = remember { equalizerPresets() }
    val hertz = remember { equalizerFrequencies() }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 24.dp)) {
        Head(t("Equalizer"))
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
            for (preset in presets) Chip(when (preset.key) { "flat" -> t("Flat"); "bass" -> t("Bass"); "voice" -> t("Voice"); "night" -> t("Night"); else -> preset.key }, Settings.preset == preset.key) { Settings.choose(preset.key); EqualizerState.set(Settings.bands) }
            if (Settings.preset == "custom") Chip(t("Custom"), true) {}
        }
        Spacer(Modifier.height(8.dp))
        val bands = Settings.bands
        hertz.forEachIndexed { band, tone ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Words(hertzText(tone), Type.digits, Modifier.width(44.dp), Ink.faint)
                Rail(((bands[band] + 12) / 24).toFloat(), hertzText(tone), Modifier.weight(1f), middle = true) { value ->
                    Settings.setBand(band, ((value * 24 - 12) * 2).roundToInt() / 2.0); EqualizerState.set(Settings.bands)
                }
                Words("%+.1f".format(java.util.Locale.ROOT, bands[band]), Type.digits, Modifier.width(46.dp), Ink.faint, align = androidx.compose.ui.text.style.TextAlign.End)
            }
        }
        Output()
        Head(t("Speed"), speedText(Playback.speed))
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) { for (rate in remember { speedChoices() }) Chip(speedText(rate), abs(Playback.speed - rate) < 0.001) { Playback.changeSpeed(rate) } }
        Rail(((Playback.speed - 0.5) / 1.5).toFloat(), t("Speed"), Modifier.fillMaxWidth()) { Playback.changeSpeed(0.5 + it * 1.5) }
        Words(t("The pitch stays the same at every speed."), Type.small, color = Ink.faint, lines = 2)

        Head(t("Sleep Timer"), sleepLeft())
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
            Chip(t("Off"), Playback.sleep == Playback.Sleep.Off) { Playback.sleepIn(0) }
            Chip(t("End of Song"), Playback.sleep == Playback.Sleep.EndOfSong) { Playback.sleepIn(0, true) }
            for (minutes in remember { sleepChoices() }) Chip(t("%lld min", minutes.toLong()), false) { Playback.sleepIn(minutes.toInt()) }
        }

        Head(t("Between Songs"))
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) { for (seconds in remember { crossfadeChoices() }) Chip(if (seconds == 0u) t("Off") else t("%lld s", seconds.toLong()), Settings.crossfade == seconds.toInt()) { Settings.crossfade = seconds.toInt() } }
        SwitchRow(t("DJ Mix"), t("DJ Mix brings the next song in on the beat at the current tempo when both beats are clear; otherwise the songs crossfade."), Settings.dj) { Settings.dj = it }

        Head(t("Smart Shuffle"))
        SwitchRow(t("Smart Shuffle"), t("Tap Shuffle twice for smart shuffle: songs heard lately come later, and recommendations in the spirit of the queue join it."), Settings.smartEnabled) { Settings.smartEnabled = it }
        if (Settings.smartEnabled) {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { Words(t("Familiar"), Type.small, color = Ink.faint); Words(t("New"), Type.small, color = Ink.faint) }
            Rail((Settings.smartShare * 2).toFloat(), t("New"), Modifier.fillMaxWidth()) { Settings.smartShare = (it * 10).roundToInt() / 20.0 }
        }
        Spacer(Modifier.height(16.dp))
    }
}

/** Where the sound goes: the system's own list of speakers and headphones. */
@Composable
private fun Output() {
    val context = LocalContext.current
    Row(Modifier.fillMaxWidth().padding(top = 18.dp).press(sink = 0.985f) { chooseOutput(context) }.height(48.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Sign(Signs.phone, size = 21.dp); Words(t("Speakers and Headphones"), Type.row, Modifier.weight(1f)); Sign(Signs.right, size = 18.dp, color = Ink.faint)
    }
}

private fun chooseOutput(context: Context) {
    if (Build.VERSION.SDK_INT >= 34 && runCatching { MediaRouter2.getInstance(context).showSystemOutputSwitcher() }.getOrDefault(false)) return
    // Before Android 14 the same list opens through the system's shade.
    if (Build.VERSION.SDK_INT >= 30) runCatching { context.sendBroadcast(Intent("com.android.systemui.action.LAUNCH_MEDIA_OUTPUT_DIALOG").setPackage("com.android.systemui").putExtra("package_name", context.packageName)) }.onSuccess { return }
    runCatching { context.startActivity(Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS)) }
}

/** What is left on the sleep timer, counted once a second while the sheet is open. */
@Composable
private fun sleepLeft(): String? {
    val sleep = Playback.sleep as? Playback.Sleep.At ?: return null
    var left by remember(sleep) { mutableStateOf(sleep.end - android.os.SystemClock.elapsedRealtime()) }
    LaunchedEffect(sleep) { while (true) { left = sleep.end - android.os.SystemClock.elapsedRealtime(); delay(1000) } }
    return DateUtils.formatElapsedTime((left / 1000).coerceAtLeast(0))
}

// endregion
// region Settings

@Composable
fun OptionsPage() {
    val context = LocalContext.current
    val save = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/json")) { place -> if (place != null) move(place, out = true) }
    val open = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { place -> waiting = place }
    waiting?.let { place ->
        Sheet({ waiting = null }) {
            Column(Modifier.padding(horizontal = 24.dp, vertical = 10.dp), Arrangement.spacedBy(8.dp)) {
                Words(t("Import this library?"), Type.title, lines = 2)
                Words(t("Adding keeps what is here and brings the liked songs, playlists and albums of the file."), Type.body, Modifier.padding(bottom = 12.dp), Ink.soft, 4)
                Capsule(t("Add to My Library"), Modifier.fillMaxWidth(), main = true) { waiting = null; move(place, out = false) }
                Capsule(t("Replace My Library"), Modifier.fillMaxWidth()) { waiting = null; Ask.open(t("Replace My Library"), t("The likes and playlists that are here now will be gone."), t("Replace")) { move(place, out = false, replace = true) } }
            }
        }
    }
    val saved = Downloads.saved
    val room by produceState<Long?>(null, saved) { value = withContext(Dispatchers.IO) { saved.sumOf { Downloads.file(it.item.id)?.length() ?: 0L } } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
        item { BackRow(t("Settings")) }
        item { Column(Modifier.padding(horizontal = SIDE)) { Head(t("Accounts")) } }
        for (service in listOf(AccountService.YOU_TUBE, AccountService.SPOTIFY)) item("account:$service") { Account(service) }
        item { Words(t("Sign in to see your own YouTube Music home and to bring your likes and playlists into the library. The sign-in stays on this phone."), Type.small, Modifier.padding(horizontal = SIDE, vertical = 6.dp), Ink.faint, 4) }
        item {
            Column(Modifier.padding(horizontal = SIDE)) {
                UpdatePlate(closing = false)
                Head(t("Sound"))
            }
        }
        item { Line(Signs.sound, t("Equalizer, speed, crossfade")) { Nav.sound = true } }
        item {
            Column(Modifier.padding(horizontal = SIDE)) {
                SwitchRow(t("Best Quality"), t("More detail, more data. Off saves mobile data."), Settings.bestQuality) { Settings.bestQuality = it; setBestQuality(it) }
                Head(t("Look"))
                SwitchRow(t("Light from the Cover"), t("The pages take the colours of the song that plays."), Settings.coverLight) { Settings.coverLight = it }
                Head(t("Library"))
            }
        }
        item { Line(Signs.phone, t("Sync with Computer")) { Nav.over = Over.Scan() } }
        item { Line(Signs.after, t("Save the library to a file")) { save.launch("Devil Music.json") } }
        item { Line(Signs.folder, t("Add a library from a file")) { open.launch(arrayOf("application/json", "text/*", "application/octet-stream")) } }
        item { Line(Signs.clock, t("Clear Recently Played")) { Ask.open(t("Clear Recently Played"), t("Your likes and playlists stay."), t("Clear")) { Library.clearRecent() } } }
        item { Line(Signs.stats, t("Clear Listening Stats")) { Ask.open(t("Clear Listening Stats"), t("Your likes and playlists stay."), t("Clear")) { Library.clearStats() } } }
        item { Column(Modifier.padding(horizontal = SIDE)) { Head(t("Storage")) } }
        item { Line(Signs.load1, t("Downloaded songs"), value = room?.let { "%.0f MB".format(it / 1e6) }) { Nav.open(Place.Downloaded) } }
        item {
            var clearing by remember { mutableStateOf(false) }
            Line(Signs.trash, t("Clear Playback Cache"), busy = clearing) {
                if (!clearing) { clearing = true; DevilApp.scope.launch { try { clearAudioCache(); Library.message = t("The playback cache is empty") } catch (error: Exception) { Library.message = Core.words(error) } finally { clearing = false } } }
            }
        }
        item { Column(Modifier.padding(horizontal = SIDE)) { Head(t("Downloads by link")) } }
        item {
            LaunchedEffect(Unit) { PythonEngine.warm() }
            Line(Signs.load0, t("Update yt-dlp"), busy = PythonEngine.updating, value = PythonEngine.told ?: PythonEngine.version) { PythonEngine.update() }
        }
        item { Words(t("Sites change often; a newer yt-dlp from GitHub keeps them working. YouTube links use Devil Music's own engine."), Type.small, Modifier.padding(horizontal = SIDE, vertical = 6.dp), Ink.faint, 4) }
        item { Column(Modifier.padding(horizontal = SIDE)) { Head(t("App")) } }
        item {
            val state = Updates.state
            Line(Signs.phone, t("Check for Updates"), busy = state == Updates.State.Checking, value = when (state) {
                is Updates.State.Failed -> state.message
                Updates.State.None -> BuildConfig.VERSION_NAME
                else -> null
            }) { Updates.check(manual = true) }
        }
        item { Line(Signs.note, t("Music core"), value = remember { runCatching { coreVersion() }.getOrDefault("") }) {} }
        item { Line(Signs.globe, t("Source code on GitHub")) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/Pronexsteam/deviload"))) } } }
    }
}

/** The file chosen as a library, until the listener says what to do with it. */
private var waiting by mutableStateOf<Uri?>(null)

/** One service: signed in or not, with what can be done. */
@Composable
private fun Account(service: AccountService) {
    val own = Library.isIn(service)
    Row(Modifier.fillMaxWidth().padding(start = SIDE, end = SIDE).heightIn(min = 62.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Sign(if (service == AccountService.SPOTIFY) Signs.wave else Signs.note, size = 23.dp)
        Column(Modifier.weight(1f)) { Words(service.title, Type.row); Words(if (own) t("Signed in") else t("Not signed in"), Type.small, color = Ink.faint) }
        if (Library.syncing == service) Ring(null, size = 20.dp)
        else if (own) {
            Chip(t("Sync"), false) { Library.sync(service) }
            Chip(t("Sign Out"), false) { Ask.open(t("Sign Out"), service.title, t("Sign Out")) { Library.leave(service) } }
        } else Chip(t("Sign In"), true) { Nav.over = Over.SignIn(service) }
    }
}

private fun move(place: Uri, out: Boolean, replace: Boolean = false) {
    DevilApp.scope.launch {
        try {
            val files = DevilApp.app.contentResolver
            if (out) {
                val text = Library.export()
                withContext(Dispatchers.IO) { files.openOutputStream(place, "wt")!!.use { it.write(text.toByteArray()) } }
                Library.message = t("The library is saved")
            } else {
                val text = withContext(Dispatchers.IO) { files.openInputStream(place)!!.use { it.readBytes() }.toString(Charsets.UTF_8) }
                val got = Library.import(text, replace)
                Library.message = t("Added: %1\$lld liked, %2\$lld playlists", got.liked.toLong(), got.playlists.toLong())
            }
        } catch (error: Exception) { Library.message = Core.words(error) }
    }
}

// endregion
