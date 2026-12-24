package com.pronexsteam.devilmusic.ui

import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.R
import com.pronexsteam.devilmusic.core.LyricLine
import com.pronexsteam.devilmusic.core.Lyrics
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.data.Share
import com.pronexsteam.devilmusic.player.Motion
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

private val Round = FontFamily(Font(R.font.nunito_medium, FontWeight.Medium), Font(R.font.nunito_bold, FontWeight.Bold))

/** The letters of the look; null is the app's own family. */
val Look.Face.family: FontFamily? get() = when (this) { Look.Face.standard -> null; Look.Face.rounded -> Round; Look.Face.serif -> FontFamily.Serif; Look.Face.mono -> FontFamily.Monospace }
val LocalFace = compositionLocalOf<FontFamily?> { null }

// region Background

/** A picture without focus over the whole box. */
@Composable
fun SoftCover(picture: Bitmap, modifier: Modifier = Modifier) = Image(picture.asImageBitmap(), null, modifier, contentScale = ContentScale.Crop, filterQuality = FilterQuality.High)

/** What the full player stands on: the cover's colours, the cover without focus, one colour, or the song's Canvas. */
@Composable
fun LookBackground() {
    val light = songColours()
    val back = Looks.now.background
    val film by animateFloatAsState(if (back == Look.Back.canvas && Motion.ready) 1f else 0f, tween(700), label = "canvas")
    Box(Modifier.fillMaxSize().background(Ink.night)) {
        when (back) {
            Look.Back.blurredCover -> {
                AnimatedContent(Playback.softCover, Modifier.fillMaxSize(), transitionSpec = { fadeIn(tween(900)) togetherWith fadeOut(tween(900)) }, label = "soft") { if (it != null) SoftCover(it, Modifier.fillMaxSize().graphicsLayer { scaleX = 1.15f; scaleY = 1.15f }) else Spacer(Modifier.fillMaxSize()) }
                Spacer(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0x4D0B0A0C), 0.5f to Color(0x660B0A0C), 1f to Color(0xB30B0A0C))))
            }
            Look.Back.solid -> Spacer(Modifier.fillMaxSize().background(light[0]).background(Color(0x400B0A0C)))
            else -> Spacer(Modifier.fillMaxSize().drawBehind {
                // The room is lit by the cover: one light above, a second from the side, dark at the feet.
                drawRect(Brush.verticalGradient(0f to light[0], 0.62f to light[1].copy(alpha = 0.55f), 1f to Ink.night))
                drawRect(Brush.radialGradient(listOf(light[2].copy(alpha = 0.75f), Color.Transparent), Offset(size.width * 0.95f, size.height * 0.34f), size.width * 0.95f))
                drawRect(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Ink.night.copy(alpha = 0.72f)))
            })
        }
        if (back == Look.Back.canvas) Box(Modifier.fillMaxSize().graphicsLayer { alpha = film }) {
            CanvasFilm(Modifier.fillMaxSize())
            Spacer(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0x59000000), 0.35f to Color(0x26000000), 0.62f to Color(0x8C000000), 1f to Color(0xD9000000))))
        }
    }
}

// endregion
// region The line now

/** The line sung now; null before the first one. */
private fun lineAt(lyrics: Lyrics, now: Double) = lyrics.lines.indexOfLast { it.start <= now + 0.15 }

private fun chipOf(lyrics: Lyrics, now: Double): String? {
    if (lyrics.instrumental) return t("Instrumental")
    if (lyrics.lines.isEmpty()) return if (lyrics.plain == null) null else t("Lyrics")
    val place = lineAt(lyrics, now)
    if (place < 0) return t("Instrumental")
    val line = lyrics.lines[place]
    val next = lyrics.lines.getOrNull(place + 1)?.start ?: Double.MAX_VALUE
    // A long rest after a line that has ended: the music alone.
    val rests = line.end?.let { now > it + 1 && next - now > 2 } == true
    return if (rests || line.text.isBlank()) t("Instrumental") else line.text.trim()
}

/** One small line under the song: what is sung now. The old line leaves at the top, the new one comes from below. */
@Composable
fun LyricChip(modifier: Modifier = Modifier, onOpen: () -> Unit) {
    val lyrics = (Playback.words as? Playback.Words.Loaded)?.lyrics
    val position = rememberPosition()
    val line by remember(lyrics) { derivedStateOf { lyrics?.let { chipOf(it, position.value) } } }
    Box(modifier.fillMaxWidth().height(28.dp), Alignment.CenterStart) {
        AnimatedVisibility(line != null, enter = fadeIn(tween(300)), exit = fadeOut(tween(200))) {
            Row(Modifier.press(sink = 0.98f, onClick = onOpen), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Sign(Signs.note, size = 15.dp, color = Ink.soft)
                AnimatedContent(line.orEmpty(), Modifier.weight(1f, fill = false).clipToBounds(), transitionSpec = { (slideInVertically(tween(360, easing = FastOutSlowInEasing)) { it } + fadeIn(tween(260, 60))) togetherWith (slideOutVertically(tween(320, easing = FastOutSlowInEasing)) { -it } + fadeOut(tween(200))) using SizeTransform(clip = false) }, label = "line") {
                    Words(it, Type.row, Modifier.basicMarquee(initialDelayMillis = 900, velocity = 38.dp), Ink.soft)
                }
                Sign(Signs.right, size = 13.dp, color = Ink.faint)
            }
        }
    }
}

/** The line now and the two after it, under a small cover. */
@Composable
fun LyricPreview(modifier: Modifier = Modifier, onOpen: () -> Unit) {
    val look = Looks.now
    val lines = (Playback.words as? Playback.Words.Loaded)?.lyrics?.lines.orEmpty()
    val position = rememberPosition()
    val now by remember(lines) { derivedStateOf { lines.indexOfLast { it.start <= position.value + 0.15 }.coerceAtLeast(0) } }
    val middle = look.side == Look.Side.center
    Box(modifier.fillMaxWidth().heightIn(min = 118.dp).press(sink = 0.985f, onClick = onOpen), if (middle) Alignment.TopCenter else Alignment.TopStart) {
        AnimatedContent(now, transitionSpec = { (slideInVertically(tween(420, easing = FastOutSlowInEasing)) { it / 4 } + fadeIn(tween(300))) togetherWith (slideOutVertically(tween(420, easing = FastOutSlowInEasing)) { -it / 4 } + fadeOut(tween(220))) using SizeTransform(clip = false) }, label = "lines") { from ->
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(7.dp), if (middle) Alignment.CenterHorizontally else Alignment.Start) {
                for ((place, line) in lines.drop(from).take(3).withIndex()) {
                    val style = if (place == 0) Type.sung.copy(fontSize = Type.sung.fontSize * (0.8 * look.scale), lineHeight = Type.sung.lineHeight * (0.8 * look.scale)) else Type.shelf.copy(fontSize = Type.shelf.fontSize * (0.88 * look.scale), lineHeight = Type.shelf.lineHeight * (0.88 * look.scale))
                    Words(line.text.ifBlank { "\u266A" }, style, color = if (place == 0) Ink.white else Ink.faint, lines = 2, align = if (middle) TextAlign.Center else TextAlign.Start)
                }
            }
        }
    }
}

// endregion
// region Choosing

/** How the full player looks: ready looks, then every part of it. What is chosen shows at once behind the sheet. */
@Composable
fun LooksPage() {
    val look = Looks.now
    val context = LocalContext.current
    var naming by remember { mutableStateOf(false) }
    val open = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { place ->
        if (place != null) DevilApp.scope.launch {
            val text = withContext(Dispatchers.IO) { runCatching { context.contentResolver.openInputStream(place)!!.use { it.readNBytesUpTo(64 * 1024) }.toString(Charsets.UTF_8) }.getOrNull() }
            val found = text?.let(Look::read)
            if (found != null) Looks.add(found) else Library.message = t("This file is not a Devil Music look.")
        }
    }
    if (naming) {
        Words(t("Save Look"), Type.title, Modifier.padding(horizontal = 24.dp, vertical = 8.dp))
        NameField(look.name, t("Save")) { name -> Looks.add(look.copy(name = name.take(40))); naming = false }
        return
    }
    Column(Modifier.verticalScroll(rememberScrollState())) {
        Named(t("Looks"))
        Choices { for (ready in Look.presets) Chip(nameOf(ready), look == ready) { Looks.choose(ready) }; for (own in Looks.saved) Chip(own.name, look == own) { Looks.choose(own) } }
        Named(t("Font"))
        Choices { for ((face, name) in listOf(Look.Face.standard to t("Standard"), Look.Face.rounded to t("Rounded"), Look.Face.serif to t("Serif"), Look.Face.mono to t("Monospaced"))) Chip(name, look.font == face) { Looks.choose(look.copy(font = face)) } }
        Named(t("Background"))
        Choices { for ((back, name) in listOf(Look.Back.ambient to t("Cover Colours"), Look.Back.blurredCover to t("Blurred Cover"), Look.Back.solid to t("Solid"), Look.Back.canvas to t("Canvas"))) Chip(name, look.background == back) { Looks.choose(look.copy(background = back)) } }
        if (look.background == Look.Back.canvas) Words(t("Canvas shows a short looping video for songs that have one, from the community Canvas collection."), Type.small, Modifier.padding(start = 24.dp, end = 24.dp, top = 10.dp), Ink.faint, 3)
        Named(t("Layout"))
        Choices { for ((layout, name) in listOf(Look.Layout.large to t("Large Cover"), Look.Layout.compact to t("Compact with Lyrics"))) Chip(name, look.layout == layout) { Looks.choose(look.copy(layout = layout)) } }
        Named(t("Lyrics Size"), "${(look.scale * 100).roundToInt()}%")
        Rail(((look.scale - 0.8) / 0.6).toFloat(), t("Lyrics Size"), Modifier.fillMaxWidth().padding(horizontal = 24.dp)) { Looks.choose(Looks.now.copy(scale = ((0.8 + it * 0.6) * 20).roundToInt() / 20.0)) }
        Named(t("Lyrics Alignment"))
        Choices { for ((side, name) in listOf(Look.Side.leading to t("Left"), Look.Side.center to t("Centre"))) Chip(name, look.side == side) { Looks.choose(look.copy(side = side)) } }
        Spacer(Modifier.height(14.dp))
    }
    Deed(Signs.plus, t("Save Look")) { naming = true }
    Deed(Signs.share, t("Share Look")) { Share.look(context, look) }
    Deed(Signs.folder, t("Import Look")) { open.launch(arrayOf("application/json", "text/*", "application/octet-stream")) }
    if (look in Looks.saved) Deed(Signs.trash, t("Delete")) { Looks.remove(look); Looks.choose(Look.standard) }
}

private fun nameOf(look: Look) = when (look.name) { "Clean" -> t("Clean"); "Cinema" -> t("Cinema"); "Karaoke" -> t("Karaoke"); "Liner Notes" -> t("Liner Notes"); else -> look.name }

@Composable
private fun Named(name: String, value: String? = null) = Box(Modifier.padding(horizontal = 24.dp)) { Head(name, value) }

@Composable
private fun Choices(chips: @Composable () -> Unit) = Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 24.dp), Arrangement.spacedBy(8.dp)) { chips() }

private fun java.io.InputStream.readNBytesUpTo(most: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream(); val block = ByteArray(8192)
    while (out.size() < most) { val got = read(block); if (got < 0) break; out.write(block, 0, got) }
    return out.toByteArray()
}

// endregion
// region Card

/** A line of the words as a picture to send. */
@Composable
fun CardPage(line: String) {
    val context = LocalContext.current
    val song = Playback.current ?: return
    val picture by produceState<Bitmap?>(null, line, song.id, Playback.cover) { value = withContext(Dispatchers.Default) { Share.card(context, line, song, Playback.cover, Playback.colours, Looks.now.font) } }
    Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
        Words(t("Lyric Card"), Type.title)
        Box(Modifier.widthIn(max = 300.dp).fillMaxWidth().aspectRatio(0.8f).clip(RoundedCornerShape(24.dp)).background(Ink.raised), Alignment.Center) {
            picture?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } ?: Ring(null, size = 26.dp)
        }
        Capsule(t("Share"), Modifier.fillMaxWidth(), Signs.share, main = true, enabled = picture != null) { picture?.let { Share.picture(context, it) } }
    }
}

// endregion
