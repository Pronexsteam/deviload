package com.pronexsteam.devilmusic.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.gestures.draggable
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.gestures.rememberDraggableState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.data.Settings
import com.pronexsteam.devilmusic.player.Clip
import com.pronexsteam.devilmusic.player.Motion
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.min

val MINI = 62.dp

/** What the middle of the full player shows. */
enum class Face { COVER, WORDS, QUEUE }

/** The song's colours, passing softly from one song to the next. */
@Composable
fun songColours(): List<Color> {
    val found = Playback.colours
    return List(3) { place -> animateColorAsState(found.getOrNull(place)?.let(::Color) ?: Ink.raised, tween(900), label = "light$place").value }
}

/** The bar above the tabs: the cover, the song, play and next. A thin line under it is the progress. */
@Composable
fun MiniPlayer(modifier: Modifier = Modifier, onOpen: () -> Unit) {
    val song = Playback.current ?: return
    val position = rememberPosition(running = !Nav.player)
    Box(modifier.fillMaxWidth().height(MINI).glass(RoundedCornerShape(20.dp)).press(sink = 0.985f, onLong = { Nav.menu = Menu(song) }, onClick = onOpen)) {
        Row(Modifier.fillMaxSize().padding(start = 8.dp, end = 6.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Cover(song.picture, 46.dp, shape = RoundedCornerShape(13.dp))
            Column(Modifier.weight(1f)) {
                Words(song.title, Type.row)
                Words((Playback.phase as? Playback.Phase.Failed)?.message ?: song.artistLine, Type.small, color = Ink.faint)
            }
            PlaySign(44.dp, 24.dp)
            SignKey(Signs.next, t("Next Song"), size = 22.dp, place = 42.dp, enabled = Playback.hasNext) { Playback.next() }
        }
        Canvas(Modifier.align(Alignment.BottomCenter).fillMaxWidth().padding(horizontal = 20.dp).height(2.dp)) {
            val part = if (Playback.length > 0) (position.value / Playback.length).toFloat().coerceIn(0f, 1f) else 0f
            if (part > 0f) drawLine(Ink.alive, Offset(0f, size.height / 2), Offset(size.width * part, size.height / 2), size.height, StrokeCap.Round)
        }
    }
}

@Composable
fun PlaySign(place: Dp, side: Dp, color: Color = Ink.white) =
    Box(Modifier.size(place).press(sink = 0.86f) { Playback.toggle() }.semantics { contentDescription = if (Playback.isPlaying) t("Pause") else t("Play") }, Alignment.Center) {
        val state = if (Playback.phase == Playback.Phase.Loading) 0 else if (Playback.isPlaying) 1 else 2
        AnimatedContent(state, transitionSpec = { fadeIn(tween(130)) togetherWith fadeOut(tween(90)) }, label = "play") {
            when (it) { 0 -> Ring(null, size = side, color = color); 1 -> Sign(Signs.pause, size = side, color = color); else -> Sign(Signs.play, size = side, color = color) }
        }
    }

@Composable
fun FullPlayer(face: Face, onFace: (Face) -> Unit, onClose: () -> Unit) {
    val song = Playback.current ?: return
    DisposableEffect(Nav.player) { Clip.see(); Motion.see(); onDispose { Clip.see(); Motion.see() } }
    LaunchedEffect(song.id) { Clip.look(song) }
    LaunchedEffect(Unit) { Motion.follow() }
    LaunchedEffect(song.id, Playback.phase) { Playback.readWords() }
    CompositionLocalProvider(LocalFace provides Looks.now.font.family) { Stage(song, face, onFace, onClose) }
}

@Composable
private fun Stage(song: Track, face: Face, onFace: (Face) -> Unit, onClose: () -> Unit) = Box(Modifier.fillMaxSize()) {
    LookBackground()
    BoxWithConstraints(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
        val wide = maxWidth > maxHeight
        val side = if (wide) min(maxHeight.value * 0.74f, maxWidth.value * 0.42f).dp else min(maxWidth.value - 52, maxHeight.value * 0.44f).dp
        if (wide) Row(Modifier.fillMaxSize().padding(horizontal = 28.dp), Arrangement.spacedBy(36.dp), Alignment.CenterVertically) {
            Box(Modifier.weight(1f).fillMaxHeight(), Alignment.Center) { Middle(face, side, onFace) }
            Column(Modifier.weight(1f)) { TopRow(song, onClose); TitleRow(song); Line(face, onFace); Controls(); BottomRow(song, face, onFace) }
        } else Column(Modifier.fillMaxSize()) {
            TopRow(song, onClose, Modifier.padding(horizontal = 12.dp))
            Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) { Middle(face, side, onFace) }
            Column(Modifier.padding(horizontal = 26.dp)) { TitleRow(song); Line(face, onFace); Controls(); BottomRow(song, face, onFace) }
        }
    }
}

private const val SWITCH = "\u0000"

/** What is sung now, while the cover is large and the words are not open. */
@Composable
private fun Line(face: Face, onFace: (Face) -> Unit) = AnimatedVisibility(face == Face.COVER && Looks.now.layout == Look.Layout.large) { LyricChip(Modifier.padding(top = 6.dp)) { onFace(Face.WORDS) } }

@Composable
private fun TopRow(song: Track, onClose: () -> Unit, modifier: Modifier = Modifier) =
    Row(modifier.fillMaxWidth().height(56.dp), verticalAlignment = Alignment.CenterVertically) {
        SignKey(Signs.left, t("Close"), Modifier.graphicsLayer { rotationZ = -90f }, onClick = onClose)
        // A word that matters now, else the choice of picture, else where the song comes from.
        val under = Playback.notice ?: Clip.hint
        AnimatedContent(under ?: if (Clip.on || Clip.has == true) SWITCH else if (song.isLocal) t("On This Phone") else if (Playback.offline) t("Downloaded") else "", Modifier.weight(1f), transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(140)) }, contentAlignment = Alignment.Center, label = "top") {
            Box(Modifier.fillMaxWidth(), Alignment.Center) { if (it == SWITCH) ClipSwitch() else Words(it, Type.small, color = Ink.soft, lines = 2, align = TextAlign.Center) }
        }
        SignKey(Signs.more, t("More")) { Nav.menu = Menu(song) }
    }

@Composable
private fun Middle(face: Face, side: Dp, onFace: (Face) -> Unit) =
    AnimatedContent(face, Modifier.fillMaxSize(), transitionSpec = { fadeIn(tween(260, 60)) togetherWith fadeOut(tween(160)) }, contentAlignment = Alignment.Center, label = "face") {
        when (it) {
            Face.COVER -> if (Looks.now.layout == Look.Layout.large) Picture(side)
            else Column(Modifier.fillMaxSize().padding(horizontal = 26.dp), Arrangement.spacedBy(26.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height(side * 0.66f)) { Picture(side * 0.66f) }
                LyricPreview { onFace(Face.WORDS) }
            }
            Face.WORDS -> LyricsPage()
            Face.QUEUE -> QueuePage()
        }
    }

/** The cover, or the song's video in its place. A tap on the video opens it over the whole screen. */
@Composable
private fun Picture(side: Dp) = BoxWithConstraints(Modifier.fillMaxSize(), Alignment.Center) {
    val film by animateFloatAsState(if (Clip.on && Clip.ready) 1f else 0f, tween(420), label = "film")
    if (film < 1f) Box(Modifier.graphicsLayer { alpha = 1f - film }, Alignment.Center) { BigCover(side); if (Clip.waiting) Ring(null, size = 34.dp) }
    if (Clip.on && Clip.has != false) {
        val wide = minOf(maxWidth - 20.dp, maxHeight * Clip.shape)
        Box(Modifier.size(wide, wide / Clip.shape).graphicsLayer { alpha = film; shadowElevation = 30.dp.toPx() * film; shape = RoundedCornerShape(18.dp); clip = true }.press(Clip.ready, 0.98f) { Nav.over = Over.Clip }.semantics { contentDescription = t("Video") }) {
            // One screen at a time: the page over everything has its own.
            if (Nav.over != Over.Clip) ClipFilm(Modifier.fillMaxSize(), fill = true)
        }
    }
}

/** The cover. It is a little smaller while the song rests; a swipe to the side goes to the next or previous song. */
@Composable
private fun BigCover(side: Dp) {
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    val slide = remember { Animatable(0f) }
    val scale by animateFloatAsState(if (Playback.isPlaying) 1f else 0.9f, tween(420, easing = FastOutSlowInEasing), label = "cover")
    val far = with(LocalDensity.current) { side.toPx() }
    Box(
        Modifier.size(side)
            .draggable(rememberDraggableState { delta -> scope.launch { slide.snapTo(slide.value + delta) } }, Orientation.Horizontal, onDragStopped = { speed ->
                val go = when { slide.value < -far * 0.28f || speed < -1600 -> 1; slide.value > far * 0.28f || speed > 1600 -> -1; else -> 0 }
                if (go == 0 || (go == 1 && !Playback.hasNext) || (go == -1 && Playback.index == 0)) slide.animateTo(0f, tween(260, easing = FastOutSlowInEasing))
                else {
                    haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                    slide.animateTo(-go * far * 1.35f, tween(170))
                    if (go == 1) Playback.next() else Playback.select(Playback.index - 1, 0.0)
                    slide.snapTo(go * far * 0.5f)
                    slide.animateTo(0f, tween(300, easing = FastOutSlowInEasing))
                }
            })
            .graphicsLayer {
                translationX = slide.value; scaleX = scale; scaleY = scale
                alpha = (1f - abs(slide.value) / far).coerceIn(0f, 1f)
                shadowElevation = 34.dp.toPx(); shape = RoundedCornerShape(22.dp); clip = true
                ambientShadowColor = Color.Black; spotShadowColor = Color.Black
            }
            .background(Ink.raised),
        Alignment.Center,
    ) {
        Sign(Signs.note, size = side * 0.3f, color = Ink.faint.copy(alpha = 0.2f))
        val picture = Playback.cover
        AnimatedContent(picture, transitionSpec = { fadeIn(tween(320)) togetherWith fadeOut(tween(320)) }, label = "picture") {
            if (it != null) Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) else Spacer(Modifier.fillMaxSize())
        }
    }
}

@Composable
private fun TitleRow(song: Track) =
    Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Words(song.title, Type.title)
            val artist = song.artists.firstOrNull()
            val failed = (Playback.phase as? Playback.Phase.Failed)?.message
            Words(failed ?: song.artistLine, Type.body, if (artist != null && failed == null) Modifier.press { Nav.open(Place.Lookup(ItemKind.ARTIST, artist, artist)) } else Modifier, Ink.soft, if (failed != null) 3 else 1)
        }
        if (song.isStreamable) {
            val liked = Library.isLiked(song)
            val beat = remember { Animatable(1f) }
            val scope = rememberCoroutineScope()
            SignKey(if (liked) Signs.heart1 else Signs.heart0, if (liked) t("Remove from Liked") else t("Like"), Modifier.graphicsLayer { scaleX = beat.value; scaleY = beat.value }, size = 27.dp, color = if (liked) Ink.alive else Ink.white) {
                Library.toggleLike(song)
                if (!liked) scope.launch { beat.snapTo(0.8f); beat.animateTo(1.14f, tween(130)); beat.animateTo(1f, tween(170)) }
            }
        }
    }

@Composable
private fun Controls() {
    Progress(Modifier.padding(top = 12.dp))
    Row(Modifier.fillMaxWidth().padding(top = 6.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        val mode = Playback.shuffle
        val again = Playback.repeat
        SignKey(if (mode == Playback.Shuffle.SMART) Signs.smart else Signs.shuffle, if (mode == Playback.Shuffle.SMART) t("Smart Shuffle") else t("Shuffle"), Modifier.lit(mode != Playback.Shuffle.OFF), size = 22.dp, color = if (mode == Playback.Shuffle.OFF) Ink.soft else Ink.white) { Playback.cycleShuffle() }
        SignKey(Signs.back, t("Previous Song"), size = 34.dp, place = 60.dp) { Playback.previous() }
        Box(Modifier.size(74.dp).clip(CircleShape).background(Ink.white), Alignment.Center) { PlaySign(74.dp, 32.dp, Ink.night) }
        SignKey(Signs.next, t("Next Song"), size = 34.dp, place = 60.dp, enabled = Playback.hasNext) { Playback.next() }
        SignKey(if (again == Playback.Repeat.ONE) Signs.loop1 else Signs.loop, t("Repeat"), Modifier.lit(again != Playback.Repeat.OFF), size = 22.dp, color = if (again == Playback.Repeat.OFF) Ink.soft else Ink.white) { Playback.cycleRepeat() }
    }
}

/** What is switched on lies on a lighter plate. */
private fun Modifier.lit(on: Boolean) = if (on) this.clip(CircleShape).background(Ink.chosen) else this

@Composable
private fun BottomRow(song: Track, face: Face, onFace: (Face) -> Unit) =
    Row(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 10.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
        SignKey(Signs.words, t("Lyrics"), Modifier.lit(face == Face.WORDS), size = 22.dp) { onFace(if (face == Face.WORDS) Face.COVER else Face.WORDS) }
        SignKey(Signs.sound, t("Sound"), Modifier.lit(Settings.preset != "flat" || Playback.speed != 1.0 || Playback.sleep != Playback.Sleep.Off), size = 22.dp) { Nav.sound = true }
        SignKey(Signs.look, t("Looks"), size = 22.dp) { Nav.looks = true }
        SignKey(Signs.plus, t("Add to Playlist\u2026"), size = 23.dp, enabled = song.canFile) { Nav.picking = listOf(song) }
        if (!song.isLocal) DownloadKey(song)
        SignKey(Signs.list, t("Up Next"), Modifier.lit(face == Face.QUEUE), size = 22.dp) { onFace(if (face == Face.QUEUE) Face.COVER else Face.QUEUE) }
    }

/** The position: a thin line that grows under the finger. The song jumps when the finger lets go. */
@Composable
fun Progress(modifier: Modifier = Modifier) {
    val haptic = LocalHapticFeedback.current
    var held by remember { mutableStateOf<Float?>(null) }
    val position = rememberPosition()
    val thick by animateFloatAsState(if (held != null) 9f else 4f, tween(160), label = "thick")
    val length by rememberUpdatedState(Playback.length)
    Column(modifier.fillMaxWidth()) {
        Canvas(
            Modifier.fillMaxWidth().height(30.dp)
                .semantics {
                    contentDescription = t("Position")
                    progressBarRangeInfo = ProgressBarRangeInfo(if (length > 0) (Playback.position / length).toFloat().coerceIn(0f, 1f) else 0f, 0f..1f)
                    setProgress { Playback.seek(it * length); true }
                }
                .pointerInput(Unit) {
                    awaitEachGesture {
                        val down = awaitFirstDown()
                        if (length <= 0) return@awaitEachGesture
                        down.consume()
                        held = (down.position.x / size.width).coerceIn(0f, 1f)
                        val ended = horizontalDrag(down.id) { change -> held = (change.position.x / size.width).coerceIn(0f, 1f); if (change.positionChange() != Offset.Zero) change.consume() }
                        if (ended) held?.let { Playback.seek(it * length); haptic.performHapticFeedback(HapticFeedbackType.SegmentTick) }
                        held = null
                    }
                },
        ) {
            val part = held ?: if (length > 0) (position.value / length).toFloat().coerceIn(0f, 1f) else 0f
            val high = thick.dp.toPx(); val y = size.height / 2; val edge = high / 2
            drawLine(Color.White.copy(alpha = 0.2f), Offset(edge, y), Offset(size.width - edge, y), high, StrokeCap.Round)
            if (part > 0f) drawLine(Ink.alive, Offset(edge, y), Offset(edge + (size.width - high) * part, y), high, StrokeCap.Round)
        }
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            // Whole seconds only, so the numbers compose once a second and not sixty times.
            val now by remember { androidx.compose.runtime.derivedStateOf { (held?.let { it * length } ?: position.value).toInt() } }
            Words(timeText(now.toDouble()), Type.digits, color = if (held != null) Ink.white else Ink.faint)
            Words("-" + timeText((length - now).coerceAtLeast(0.0)), Type.digits, color = Ink.faint)
        }
    }
}

private val ROW = 60.dp

/** Up next: a tap plays, the handle moves, the cross takes away. */
@Composable
private fun QueuePage() {
    val songs = Playback.upNext
    val keys = remember(songs) { val seen = HashMap<String, Int>(); songs.map { song -> val n = seen.merge(song.id, 1, Int::plus); "${song.id}#$n" } }
    var dragged by remember { mutableIntStateOf(-1) }
    var shift by remember { mutableFloatStateOf(0f) }
    val row = with(LocalDensity.current) { ROW.toPx() }
    val haptic = LocalHapticFeedback.current
    LazyColumn(Modifier.fillMaxSize().faded(0.015f, 0.09f), contentPadding = PaddingValues(start = 22.dp, end = 22.dp, top = 10.dp, bottom = 60.dp)) {
        item("title") { Words(if (songs.isEmpty()) t("Nothing is up next") else t("Up Next"), Type.shelf, Modifier.padding(bottom = 10.dp)) }
        itemsIndexed(songs, key = { place, _ -> keys[place] }) { place, song ->
            val here by rememberUpdatedState(place)
            val mine = place == dragged
            Row(
                (if (mine) Modifier.zIndex(1f).graphicsLayer { translationY = shift }.clip(RoundedCornerShape(14.dp)).background(Ink.sheet) else Modifier.animateItem())
                    .fillMaxWidth().height(ROW).press(sink = 0.985f, onLong = { Nav.menu = Menu(song) }) { Playback.jump(place) },
                Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
            ) {
                Cover(song.picture, 46.dp, shape = RoundedCornerShape(8.dp))
                Column(Modifier.weight(1f)) {
                    Words(song.title, Type.row)
                    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
                        if (Playback.isRecommendation(song)) Sign(Signs.smart, size = 13.dp, color = Ink.soft)
                        Words(song.artistLine, Type.small, color = Ink.soft)
                    }
                }
                SignKey(Signs.close, t("Remove"), size = 16.dp, place = 38.dp, color = Ink.faint) { Playback.removeUpNext(place) }
                Box(Modifier.size(38.dp).semantics { contentDescription = t("Move") }.pointerInput(Unit) {
                    detectVerticalDragGestures(
                        onDragStart = { dragged = here; shift = 0f; haptic.performHapticFeedback(HapticFeedbackType.LongPress) },
                        onDragEnd = { dragged = -1; shift = 0f }, onDragCancel = { dragged = -1; shift = 0f },
                    ) { change, delta ->
                        change.consume()
                        shift += delta
                        while (shift > row / 2 && dragged < Playback.upNext.lastIndex) { Playback.moveUpNext(dragged, dragged + 1); dragged++; shift -= row }
                        while (shift < -row / 2 && dragged > 0) { Playback.moveUpNext(dragged, dragged - 1); dragged--; shift += row }
                    }
                }, Alignment.Center) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { repeat(2) { Box(Modifier.width(17.dp).height(1.8.dp).clip(CircleShape).background(Ink.faint)) } }
                }
            }
        }
    }
}
