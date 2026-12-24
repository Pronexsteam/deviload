package com.pronexsteam.devilmusic.ui

import android.graphics.Bitmap
import android.text.format.Formatter
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.timeText
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LinkDownloads
import com.pronexsteam.devilmusic.data.LinkJob
import com.pronexsteam.devilmusic.data.LinkPreview
import com.pronexsteam.devilmusic.data.LinkState
import com.pronexsteam.devilmusic.data.PythonEngine
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Downloads by link: the field, the card of the link, and everything that was downloaded. Side by side on a wide screen. */
@Composable
fun LinksPageView() {
    // The clipboard may be looked at only while the app has the focus.
    val focused = LocalWindowInfo.current.isWindowFocused
    LaunchedEffect(focused) { if (focused) LinkDownloads.checkClipboard() }
    LaunchedEffect(Unit) { delay(600); PythonEngine.warm() }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val half = maxWidth * 0.48f
        val beside = maxWidth >= 600.dp
        if (maxWidth >= WIDE) Row(Modifier.fillMaxSize()) {
            Column(Modifier.width(half).verticalScroll(rememberScrollState()).padding(pagePadding())) {
                PageHead(t("Downloads"))
                AskPart(beside = false)
            }
            LazyColumn(Modifier.weight(1f), contentPadding = pagePadding(14.dp)) { files() }
        } else LazyColumn(Modifier.fillMaxSize(), contentPadding = pagePadding()) {
            item("head") { PageHead(t("Downloads")) }
            item("ask") { AskPart(beside) }
            files()
        }
    }
}

// region The link

@Composable
private fun AskPart(beside: Boolean) {
    Column(Modifier.fillMaxWidth().padding(horizontal = SIDE), Arrangement.spacedBy(14.dp)) {
        Field()
        val card = LinkDownloads.preview
        val problem = LinkDownloads.problem
        val under = Modifier.padding(horizontal = 6.dp)
        when {
            card != null -> Card(card, beside)
            LinkDownloads.probing -> Row(under.padding(vertical = 10.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Ring(null, size = 20.dp, color = Ink.soft)
                Words(t("Reading the link\u2026"), Type.body, color = Ink.soft)
            }
            problem != null -> Words(problem, Type.body, under, lines = 5)
            LinkDownloads.offered -> Words(t("A link is on the clipboard."), Type.small, under, color = Ink.soft, lines = 2)
            LinkDownloads.jobs.isEmpty() -> Words(t("YouTube, TikTok, Instagram and many more, as a video or only the sound. In another app tap Share and choose Deviload."), Type.small, under, color = Ink.faint, lines = 4)
        }
    }
}

@Composable
private fun Field() {
    val keyboard = LocalFocusManager.current
    val text = LinkDownloads.link
    fun read() { keyboard.clearFocus(); LinkDownloads.read(text) }
    // A whole link needs no key pressed: it is read when the typing rests.
    LaunchedEffect(text) { if (LinkDownloads.isNew(text)) { delay(500); read() } }
    Row(Modifier.fillMaxWidth().height(56.dp).glass(CircleShape, Ink.sheet).padding(start = 19.dp, end = 5.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Sign(Signs.link, size = 20.dp, color = Ink.soft)
        Box(Modifier.weight(1f), Alignment.CenterStart) {
            if (text.isEmpty()) Words(t("Paste a link"), Type.body, color = Ink.faint)
            BasicTextField(
                text, { LinkDownloads.link = it }, Modifier.fillMaxWidth(), textStyle = Type.body.copy(color = Ink.white), singleLine = true, cursorBrush = SolidColor(Ink.alive),
                keyboardOptions = KeyboardOptions(KeyboardCapitalization.None, autoCorrectEnabled = false, keyboardType = KeyboardType.Uri, imeAction = ImeAction.Go),
                keyboardActions = KeyboardActions(onGo = { read() }),
            )
        }
        if (text.isNotEmpty()) SignKey(Signs.close, t("Clear"), size = 17.dp, color = Ink.soft) { LinkDownloads.clear() }
        else Capsule(t("Paste"), main = LinkDownloads.offered) { keyboard.clearFocus(); LinkDownloads.paste() }
    }
}

/** What was found under the link, and in what way to take it. `beside`: the picture stands left of the rest. */
@Composable
private fun Card(card: LinkPreview, beside: Boolean) {
    val outer = Modifier.fillMaxWidth().glass(RoundedCornerShape(24.dp), Ink.raised).padding(12.dp)
    if (beside) Row(outer, Arrangement.spacedBy(18.dp), Alignment.CenterVertically) {
        Picture(card, Modifier.weight(1f))
        Column(Modifier.weight(1f), Arrangement.spacedBy(14.dp)) { Choice(card) }
    } else Column(outer, Arrangement.spacedBy(14.dp)) {
        Picture(card, Modifier.fillMaxWidth())
        Choice(card)
    }
}

@Composable
private fun Picture(card: LinkPreview, modifier: Modifier) =
    Box(modifier.aspectRatio(16f / 9f)) {
        Still(card.picture, 480, Modifier.fillMaxSize(), RoundedCornerShape(16.dp), if (card.hasVideo) Signs.film else Signs.note, 40.dp)
        card.seconds?.let {
            val pill = Modifier.align(Alignment.BottomEnd).padding(9.dp).clip(CircleShape).background(Color(0xB3000000))
            Words(timeText(it), Type.digits, pill.padding(horizontal = 9.dp, vertical = 4.dp))
        }
    }

@Composable
private fun Choice(card: LinkPreview) {
    Column(Modifier.padding(horizontal = 4.dp), Arrangement.spacedBy(3.dp)) {
        Words(card.title.ifEmpty { card.url }, Type.shelf, lines = 2)
        Words(listOf(card.uploader, card.site).filter { it.isNotEmpty() }.joinToString(" \u00B7 "), Type.small, color = Ink.faint)
    }
    // Only heights below the best one: a choice that changes nothing is not shown.
    val best = card.heights.maxOrNull() ?: 0
    val heights = listOf(1080, 720, 480).filter { it < best }
    LaunchedEffect(card.url) { if (LinkDownloads.quality !in heights) LinkDownloads.quality = 0 }
    if (heights.isNotEmpty()) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        Chip(t("Best"), LinkDownloads.quality == 0) { LinkDownloads.quality = 0 }
        for (height in heights) Chip("${height}p", LinkDownloads.quality == height) { LinkDownloads.quality = height }
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) {
        if (card.hasVideo) Capsule(t("Video file"), Modifier.weight(1f), Signs.film, main = true) { LinkDownloads.download(soundOnly = false) }
        if (card.hasSound) Capsule(t("Audio"), Modifier.weight(1f), Signs.note, main = !card.hasVideo) { LinkDownloads.download(soundOnly = true) }
    }
}

/** A still of a video as it is, not cut to a square. */
@Composable
private fun Still(url: String, pixels: Int, modifier: Modifier, shape: RoundedCornerShape, sign: ImageVector, side: Dp) {
    var picture by remember(url) { mutableStateOf<Bitmap?>(Covers.readyStill(url, pixels)) }
    val light = remember(url) { Animatable(if (picture != null) 1f else 0f) }
    LaunchedEffect(url) {
        if (picture == null) {
            picture = Covers.still(url, pixels)
            if (picture != null) light.animateTo(1f, tween(220))
        }
    }
    Box(modifier.clip(shape).background(Ink.plate), Alignment.Center) {
        if (picture == null) Sign(sign, size = side, color = Ink.faint.copy(alpha = 0.3f))
        picture?.let { Image(it.asImageBitmap(), null, Modifier.fillMaxSize().graphicsLayer { alpha = light.value }, contentScale = ContentScale.Crop) }
    }
}

// endregion
// region The files

private fun LazyListScope.files() {
    val jobs = LinkDownloads.jobs
    if (jobs.isEmpty()) {
        if (LinkDownloads.preview == null) item("none") { Empty(Signs.load0, t("Your downloads appear here. The files are kept in the Download folder, under Deviload.")) }
        return
    }
    item("files") {
        Row(Modifier.fillMaxWidth().padding(start = SIDE, end = SIDE, top = 22.dp, bottom = 4.dp).heightIn(min = 36.dp), verticalAlignment = Alignment.CenterVertically) {
            Words(t("Files"), Type.shelf, Modifier.weight(1f))
            if (jobs.any { !it.isActive }) Words(t("Clear"), Type.small, Modifier.press { LinkDownloads.clearFinished() }.padding(vertical = 8.dp), color = Ink.soft)
        }
    }
    items(jobs, key = { it.id }) { job -> JobRow(job, Modifier.animateItem().padding(horizontal = SIDE)) }
}

@Composable
private fun JobRow(job: LinkJob, modifier: Modifier) {
    val open = rememberOpener()
    val done = job.state == LinkState.FINISHED
    val failed = job.state == LinkState.FAILED
    Row(modifier.fillMaxWidth().press(done, 0.985f, onLong = { Nav.job = job.id }) { open(job, false) }.padding(vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Still(job.picture, 120, Modifier.size(104.dp, 58.5.dp), RoundedCornerShape(10.dp), if (job.soundOnly) Signs.note else Signs.film, 22.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Words(job.title.ifEmpty { job.url }, Type.row, lines = if (job.isActive) 1 else 2)
            if (job.state == LinkState.RUNNING) Way(job.part)
            Words(under(job), Type.digits, color = if (failed) Ink.soft else Ink.faint, lines = if (failed) 3 else 1)
        }
        when {
            job.isActive -> SignKey(Signs.close, t("Cancel Download"), size = 18.dp, place = 40.dp, color = Ink.soft) { LinkDownloads.cancel(job.id) }
            done -> SignKey(Signs.more, t("More"), size = 20.dp, place = 40.dp, color = Ink.faint) { Nav.job = job.id }
            else -> SignKey(Signs.turn, t("Try Again"), size = 20.dp, place = 40.dp) { LinkDownloads.retry(job.id) }
        }
    }
}

/** How far a download has come: a thin line, red because it is alive. */
@Composable
private fun Way(part: Float) {
    val shown by animateFloatAsState(part, tween(240), label = "way")
    Canvas(Modifier.fillMaxWidth().padding(vertical = 3.dp).height(3.dp)) {
        val y = size.height / 2
        drawLine(Ink.chosen, Offset(y, y), Offset(size.width - y, y), size.height, StrokeCap.Round)
        if (shown > 0f) drawLine(Ink.alive, Offset(y, y), Offset(mix(y, size.width - y, shown), y), size.height, StrokeCap.Round)
    }
}

@Composable
private fun under(job: LinkJob): String {
    val context = LocalContext.current
    fun size(bytes: Long) = Formatter.formatShortFileSize(context, bytes)
    val kind = if (job.soundOnly) t("Audio") else t("Video file")
    val parts = when (job.state) {
        LinkState.QUEUED -> listOf(kind, t("Waiting"))
        LinkState.RUNNING -> if (job.step != null) listOf(job.step) else listOfNotNull(
            "${(job.part * 100).toInt()}%",
            if (job.speed > 0) t("%@/s", size(job.speed.toLong())) else null,
            job.left?.let { t("%@ left", timeText(it)) },
        )
        LinkState.FAILED -> listOf(job.error ?: t("Could not download"))
        LinkState.CANCELLED -> listOf(kind, t("Cancelled"))
        LinkState.FINISHED -> listOfNotNull(kind, if (!job.soundOnly && job.height > 0) "${job.height}p" else null, if (job.size > 0) size(job.size) else null)
    }
    return parts.joinToString(" \u00B7 ")
}

/** Opens a file in another app, or hands it over with Share. */
@Composable
private fun rememberOpener(): (LinkJob, Boolean) -> Unit {
    val context = LocalContext.current
    // The sheet it is called from closes at once: the work must outlive it.
    return { job, share ->
        DevilApp.scope.launch {
            val intent = LinkDownloads.intent(job, share)
            if (intent == null) Library.message = t("The file is no longer on the phone.")
            else runCatching { context.startActivity(intent) }.onFailure { Library.message = t("No app here opens this file.") }
        }
    }
}

/** What can be done with a download. */
@Composable
fun JobMenu(id: String) {
    val job = LinkDownloads.jobs.firstOrNull { it.id == id } ?: return
    val open = rememberOpener()
    Column(Modifier.padding(start = 26.dp, end = 26.dp, top = 6.dp, bottom = 12.dp), Arrangement.spacedBy(3.dp)) {
        Words(job.title.ifEmpty { job.url }, Type.title, lines = 2)
        if (job.name.isNotEmpty()) Words(job.name, Type.small, color = Ink.faint, lines = 2)
    }
    if (job.state == LinkState.FINISHED) {
        Deed(Signs.play, t("Open")) { open(job, false); Nav.job = null }
        Deed(Signs.link, t("Share")) { open(job, true); Nav.job = null }
    }
    Deed(Signs.close, t("Remove from the List")) { Nav.job = null; LinkDownloads.remove(id, file = false) }
    if (job.place != null) Deed(Signs.trash, t("Delete the File")) {
        Nav.job = null
        Ask.open(t("Delete the File"), job.title, t("Delete")) { LinkDownloads.remove(id, file = true) }
    }
}

// endregion
