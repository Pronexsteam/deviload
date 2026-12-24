package com.pronexsteam.devilmusic.ui

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.core.LyricLine
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t

/** The words of the song: the line that is sung is bright, word by word where the timing is known; a tap goes there. */
@Composable
fun LyricsPage() {
    when (val words = Playback.words) {
        Playback.Words.Idle, Playback.Words.Loading -> Box(Modifier.fillMaxSize(), Alignment.Center) { Ring(null, size = 28.dp, color = Ink.soft) }
        Playback.Words.Missing -> Empty(Signs.words, t("No lyrics for this song"))
        Playback.Words.Failed -> Empty(Signs.words, t("Could not load the lyrics"))
        is Playback.Words.Loaded -> when {
            words.lyrics.instrumental -> Empty(Signs.note, t("Instrumental"))
            words.lyrics.lines.isNotEmpty() -> Timed(words.lyrics.lines)
            else -> LazyColumn(Modifier.fillMaxSize().faded(), contentPadding = PaddingValues(horizontal = 26.dp, vertical = 30.dp)) {
                item { Words(words.lyrics.plain.orEmpty(), Type.shelf.copy(lineHeight = Type.sung.lineHeight * 0.86f), color = Ink.soft, lines = Int.MAX_VALUE) }
            }
        }
    }
}

/** Lines disappear softly at the top and at the bottom. */
fun Modifier.faded(top: Float = 0.09f, bottom: Float = 0.12f) = graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
    drawContent()
    drawRect(Brush.verticalGradient(0f to Color.Transparent, top to Color.Black, 1f - bottom to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
}

@Composable
private fun Timed(lines: List<LyricLine>) {
    val position = rememberPosition()
    val now by remember(lines) { derivedStateOf { lines.indexOfLast { it.start <= position.value + 0.12 } } }
    val list = rememberLazyListState()
    var touched by remember { mutableLongStateOf(0L) }
    val moving by remember { derivedStateOf { list.isScrollInProgress } }
    var own by remember { mutableStateOf(false) }
    LaunchedEffect(moving) { if (moving && !own) touched = System.currentTimeMillis() }
    LaunchedEffect(now, lines) {
        // Someone who reads ahead is left alone for a moment.
        if (now < 0 || System.currentTimeMillis() - touched < 3500) return@LaunchedEffect
        own = true
        try {
            val seen = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == now }
            val aim = (list.layoutInfo.viewportSize.height * 0.34f).toInt()
            if (seen == null) list.scrollToItem(now)
            else list.animateScrollBy((seen.offset - aim + list.layoutInfo.beforeContentPadding).toFloat(), tween(620, easing = FastOutSlowInEasing))
        } finally { own = false }
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize().faded(), list, contentPadding = PaddingValues(start = 26.dp, end = 26.dp, top = maxHeight * 0.34f, bottom = maxHeight * 0.5f), verticalArrangement = Arrangement.spacedBy(20.dp)) {
            itemsIndexed(lines, key = { place, _ -> place }) { place, line -> Sung(line, place == now, place < now, position) }
        }
    }
}

@Composable
private fun Sung(line: LyricLine, now: Boolean, past: Boolean, position: State<Double>) {
    val glow by animateFloatAsState(if (now) 1f else 0f, tween(320), label = "line")
    var laid by remember(line) { mutableStateOf<TextLayoutResult?>(null) }
    val text = line.text.ifBlank { "\u266A" }
    val look = Looks.now
    val middle = look.side == Look.Side.center
    val style = Type.sung.copy(fontSize = Type.sung.fontSize * look.scale, lineHeight = Type.sung.lineHeight * look.scale, fontFamily = LocalFace.current ?: Type.sung.fontFamily, textAlign = if (middle) TextAlign.Center else TextAlign.Start)
    // Where each timed word stands in the line.
    val spans = remember(line) {
        var from = 0
        line.words.mapNotNull { word ->
            val clean = word.text.trim()
            val at = if (clean.isEmpty()) -1 else text.indexOf(clean, from)
            if (at < 0) null else { from = at + clean.length; Triple(at, from, word) }
        }
    }
    BasicText(
        text,
        Modifier.fillMaxWidth()
            .graphicsLayer { val s = mix(0.94f, 1f, glow); scaleX = s; scaleY = s; transformOrigin = TransformOrigin(if (middle) 0.5f else 0f, 0.5f) }
            .press(sink = 0.98f, onLong = line.text.takeIf { it.isNotBlank() }?.let { { Nav.card = it } }) { Playback.seek(line.start); if (!Playback.isPlaying) Playback.resume() }
            .drawWithContent {
                val layout = laid
                val rest = if (past) 0.38f else 0.32f
                if (layout == null) return@drawWithContent
                if (spans.isEmpty() || glow <= 0f) { drawText(layout, Ink.white.copy(alpha = mix(rest, 1f, glow))); return@drawWithContent }
                drawText(layout, Ink.white.copy(alpha = mix(rest, 0.4f, glow)))
                val time = position.value
                val sung = spans.lastOrNull { it.third.start <= time }
                if (!now) { drawText(layout, Ink.white.copy(alpha = glow * 0.6f)); return@drawWithContent }
                if (sung == null) return@drawWithContent
                val next = spans.getOrNull(spans.indexOf(sung) + 1)
                val end = sung.third.end ?: next?.third?.start ?: line.end ?: (sung.third.start + 0.4)
                val part = ((time - sung.third.start) / (end - sung.third.start).coerceAtLeast(0.05)).coerceIn(0.0, 1.0).toFloat()
                val row = layout.getLineForOffset(sung.first)
                val first = layout.getBoundingBox(sung.first).left; val last = layout.getBoundingBox((sung.second - 1).coerceAtLeast(sung.first)).right
                val x = mix(first, last, part); val soft = 14.dp.toPx()
                if (row > 0) clipRect(bottom = layout.getLineBottom(row - 1)) { drawText(layout, Ink.white) }
                clipRect(top = layout.getLineTop(row), bottom = layout.getLineBottom(row)) { drawText(layout, Brush.horizontalGradient(0f to Ink.white, 1f to Color.Transparent, startX = x - soft * 0.3f, endX = x + soft)) }
            }
            .padding(end = if (middle) 0.dp else 10.dp),
        style = style, onTextLayout = { laid = it },
    )
}
