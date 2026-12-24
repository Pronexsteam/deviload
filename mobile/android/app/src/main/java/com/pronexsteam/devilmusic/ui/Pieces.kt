package com.pronexsteam.devilmusic.ui

import android.graphics.Bitmap
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t

@Composable
fun Words(text: String, style: TextStyle, modifier: Modifier = Modifier, color: Color = Ink.white, lines: Int = 1, align: TextAlign = TextAlign.Start) =
    BasicText(text, modifier, style.copy(color = color, textAlign = align, fontFamily = LocalFace.current ?: style.fontFamily), maxLines = lines, overflow = TextOverflow.Ellipsis)

@Composable
fun Sign(sign: ImageVector, modifier: Modifier = Modifier, size: Dp = 24.dp, color: Color = Ink.white) =
    Image(rememberVectorPainter(sign), null, modifier.size(size), colorFilter = ColorFilter.tint(color))

/** A sign to press, with a place for the finger of 44 or more. */
@Composable
fun SignKey(sign: ImageVector, label: String, modifier: Modifier = Modifier, size: Dp = 24.dp, place: Dp = 46.dp, color: Color = Ink.white, enabled: Boolean = true, onClick: () -> Unit) =
    Box(modifier.size(place).press(enabled, 0.86f, onClick = onClick).semantics { contentDescription = label }, Alignment.Center) {
        Sign(sign, size = size, color = if (enabled) color else color.copy(alpha = 0.3f))
    }

/** A cover. In memory: there in the first frame. Otherwise it fades in over a quiet plate. */
@Composable
fun Cover(url: String, side: Dp, modifier: Modifier = Modifier, shape: Shape = RoundedCornerShape(10.dp), sign: ImageVector = Signs.note) {
    val pixels = with(LocalDensity.current) { side.roundToPx() }.let { (it + 47) / 48 * 48 }
    var picture by remember(url, pixels) { mutableStateOf<Bitmap?>(Covers.ready(url, pixels)) }
    val light = remember(url, pixels) { Animatable(if (picture != null) 1f else 0f) }
    LaunchedEffect(url, pixels) {
        if (picture == null) {
            picture = Covers.get(url, pixels)
            if (picture != null) light.animateTo(1f, tween(220))
        }
    }
    Box(modifier.size(side).clip(shape).background(Ink.plate), Alignment.Center) {
        if (picture == null) Sign(sign, size = side * 0.34f, color = Ink.faint.copy(alpha = 0.25f))
        picture?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize().graphicsLayer { alpha = light.value }, contentScale = ContentScale.Crop) }
    }
}

/** Three bars that move while the song sounds and rest while it does not. */
@Composable
fun Bars(playing: Boolean, modifier: Modifier = Modifier, color: Color = Ink.alive) {
    val beat = if (playing) rememberInfiniteTransition(label = "bars").animateFloat(0f, 1f, infiniteRepeatable(tween(1100, easing = LinearEasing)), label = "bars") else null
    Canvas(modifier.size(16.dp)) {
        val wide = size.width / 5
        for (bar in 0..2) {
            val wave = beat?.let { 0.62f + 0.38f * kotlin.math.sin((it.value * (bar + 1) + bar * 0.31f) * 2f * Math.PI.toFloat()) } ?: 0.3f
            val high = size.height * wave.coerceIn(0.2f, 1f)
            drawLine(color, Offset(wide * (0.5f + bar * 2), size.height), Offset(wide * (0.5f + bar * 2), size.height - high + wide / 2), wide, StrokeCap.Round)
        }
    }
}

/** A ring that fills with a download, or turns while it waits. */
@Composable
fun Ring(part: Float?, modifier: Modifier = Modifier, size: Dp = 18.dp, color: Color = Ink.white) {
    val turn = if (part == null) rememberInfiniteTransition(label = "ring").animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "ring") else null
    Canvas(modifier.size(size)) {
        val line = Stroke(2.dp.toPx(), cap = StrokeCap.Round)
        val inset = line.width / 2; val box = Size(this.size.width - line.width, this.size.height - line.width)
        drawArc(color.copy(alpha = 0.2f), 0f, 360f, false, Offset(inset, inset), box, style = line)
        drawArc(color, (turn?.value ?: 0f) - 90f, if (part == null) 90f else 360f * part, false, Offset(inset, inset), box, style = line)
    }
}

/** What the phone knows of the song: it is being saved, or it is here. */
@Composable
fun SavedMark(id: String, modifier: Modifier = Modifier) {
    val part = Downloads.active[id]
    if (part != null) Ring(part.takeIf { it > 0f }, modifier, 15.dp)
    else if (Downloads.isSaved(id)) Sign(Signs.done1, modifier, 15.dp, Ink.faint)
}

@Composable
fun SongRow(song: Track, modifier: Modifier = Modifier, number: Int? = null, side: Dp = 48.dp, mark: String? = null, onMenu: (() -> Unit)? = { Nav.menu = Menu(song) }, onClick: () -> Unit) {
    val here = Playback.current?.id == song.id
    Row(modifier.fillMaxWidth().press(song.isPlayable, 0.985f, onLong = onMenu, onClick = onClick).heightIn(min = 60.dp).padding(vertical = 5.dp).graphicsLayer { alpha = if (song.isPlayable) 1f else 0.45f },
        horizontalArrangement = Arrangement.spacedBy(13.dp), verticalAlignment = Alignment.CenterVertically) {
        if (number != null) Box(Modifier.width(28.dp), Alignment.Center) { if (here) Bars(Playback.isPlaying) else Words("$number", Type.digits, color = Ink.faint) }
        else Box(contentAlignment = Alignment.Center) {
            Cover(song.picture, side, shape = RoundedCornerShape(8.dp))
            if (here) Box(Modifier.size(side).clip(RoundedCornerShape(8.dp)).background(Color(0x99000000)), Alignment.Center) { Bars(Playback.isPlaying) }
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Words(song.title, Type.row, color = if (here) Ink.alive else Ink.white)
            Words(song.artistLine, Type.small, color = Ink.faint)
        }
        SavedMark(song.id)
        if (mark != null) Words(mark, Type.tiny, color = Ink.faint)
        song.durationSeconds?.let { Words(timeText(it.toDouble()), Type.digits, color = Ink.faint) }
        if (onMenu != null) SignKey(Signs.more, t("More"), size = 20.dp, place = 36.dp, color = Ink.faint, onClick = onMenu)
    }
}

/** An album, artist, playlist or mix as a row. */
@Composable
fun PageRow(item: Track, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().press(sink = 0.985f, onLong = { Nav.menu = Menu(item) }, onClick = onClick).padding(vertical = 6.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically) {
        Cover(item.artworkUrl, 54.dp, shape = if (item.kind == ItemKind.ARTIST) CircleShape else RoundedCornerShape(9.dp), sign = if (item.kind == ItemKind.ARTIST) Signs.person else Signs.disc)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Words(item.title, Type.row)
            Words(item.subtitle.ifEmpty { item.kindName }, Type.small, color = Ink.faint)
        }
        Sign(Signs.right, size = 18.dp, color = Ink.faint)
    }
}

@Composable
fun CardOf(item: Track, side: Dp = 148.dp, around: List<Track> = listOf(item)) {
    val round = item.kind == ItemKind.ARTIST
    Column(Modifier.width(side).press(onLong = { Nav.menu = Menu(item) }) { if (item.isPlayable) Playback.play(around, item) else Nav.open(Place.Page(item)) },
        horizontalAlignment = if (round) Alignment.CenterHorizontally else Alignment.Start) {
        Cover(item.picture, side, shape = if (round) CircleShape else RoundedCornerShape(14.dp), sign = if (round) Signs.person else if (item.kind == ItemKind.SONG) Signs.note else Signs.disc)
        Spacer(Modifier.height(9.dp))
        Words(item.title, Type.row, color = if (Playback.current?.id == item.id) Ink.alive else Ink.white, align = if (round) TextAlign.Center else TextAlign.Start)
        val under = if (item.kind == ItemKind.SONG) item.artistLine else item.subtitle
        if (under.isNotEmpty() && !round) Words(under, Type.small, color = Ink.faint)
    }
}

val SIDE = 20.dp

/** A named row: songs four to a column, everything else as cards. */
@Composable
fun ShelfRow(title: String, items: List<Track>, more: BrowseLink?, above: String? = null) {
    Column(Modifier.fillMaxWidth()) {
        if (title.isNotEmpty()) Row(Modifier.fillMaxWidth().padding(horizontal = SIDE).then(if (more != null) Modifier.press(sink = 0.985f) { Nav.open(Place.Link(more, title)) } else Modifier), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                if (above != null) Words(above, Type.small, color = Ink.faint)
                Words(title, Type.shelf)
            }
            if (more != null) Sign(Signs.right, size = 20.dp, color = Ink.faint)
        }
        Spacer(Modifier.height(12.dp))
        val songs = items.size > 4 && items.all { it.kind == ItemKind.SONG }
        LazyRow(contentPadding = PaddingValues(horizontal = SIDE), horizontalArrangement = Arrangement.spacedBy(if (songs) 18.dp else 14.dp)) {
            if (songs) itemsIndexed(items.chunked(4), key = { place, _ -> place }) { _, column ->
                Column(Modifier.width(316.dp)) { for (song in column) SongRow(song) { Playback.play(items, song) } }
            } else itemsIndexed(items, key = { place, item -> "$place:${item.id}" }) { _, item -> CardOf(item, around = items) }
        }
    }
}

/** The page's main key is white like ink on night; the others are plates. */
@Composable
fun Capsule(text: String, modifier: Modifier = Modifier, sign: ImageVector? = null, main: Boolean = false, enabled: Boolean = true, onClick: () -> Unit) {
    val ink = if (main) Ink.night else Ink.white
    Row(modifier.height(46.dp).press(enabled, onClick = onClick).clip(CircleShape).background(if (main) Ink.white else Ink.chosen).padding(horizontal = 20.dp).graphicsLayer { alpha = if (enabled) 1f else 0.4f },
        Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
        if (sign != null) Sign(sign, size = 19.dp, color = ink)
        BasicText(text, style = Type.key.copy(color = ink), maxLines = 1, autoSize = TextAutoSize.StepBased(minFontSize = Type.tiny.fontSize, maxFontSize = Type.key.fontSize))
    }
}

/** A small choice among a few: the chosen one is lighter. */
@Composable
fun Chip(text: String, chosen: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) =
    Box(modifier.height(36.dp).press(onClick = onClick).clip(CircleShape).background(if (chosen) Ink.white else Ink.plate).padding(horizontal = 15.dp), Alignment.Center) {
        Words(text, Type.key.copy(fontSize = Type.small.fontSize), color = if (chosen) Ink.night else Ink.soft)
    }

/** Waiting, or what went wrong with a way to try again. */
@Composable
fun Waiting(failure: String?, again: () -> Unit) {
    Column(Modifier.fillMaxWidth().heightIn(min = 300.dp).padding(36.dp), Arrangement.spacedBy(18.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        if (failure == null) Ring(null, size = 30.dp, color = Ink.soft)
        else {
            Words(failure, Type.body, color = Ink.soft, lines = 5, align = TextAlign.Center)
            Capsule(t("Try Again"), onClick = again)
        }
    }
}

@Composable
fun Empty(sign: ImageVector, text: String) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 40.dp, vertical = 72.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        Sign(sign, size = 42.dp, color = Ink.faint)
        Words(text, Type.body, color = Ink.soft, lines = 5, align = TextAlign.Center)
    }
}
