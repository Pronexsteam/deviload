package com.pronexsteam.devilmusic.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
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
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.pronexsteam.devilmusic.core.ListeningStats
import com.pronexsteam.devilmusic.core.StatsPeriod
import com.pronexsteam.devilmusic.core.artistLine
import com.pronexsteam.devilmusic.core.picture
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.launch
import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DayText
import java.util.Locale
import kotlin.math.pow
import kotlin.math.roundToInt

/** A bright colour that falls into a dark one: another pair for each page. */
private val PAIRS = listOf(0xFFE8284C to 0xFF3B0A1F, 0xFF7C3AED to 0xFF140A2E, 0xFFF97316 to 0xFF2A0E05, 0xFF0EA5E9 to 0xFF04172A, 0xFFDB2777 to 0xFF2A0718, 0xFF22C55E to 0xFF04200F, 0xFFE11D48 to 0xFF1F0610, 0xFFA855F7 to 0xFF12071F).map { Color(it.first) to Color(it.second) }

/** The banner that opens the story. */
val BANNER = listOf(Color(0xFFE8284C), Color(0xFF7C3AED), Color(0xFF0EA5E9))

object Dates {
    private val here: Locale get() = Locale.forLanguageTag(com.pronexsteam.devilmusic.Words.language)
    private fun day(label: String): LocalDate? = runCatching { LocalDate.parse(if (label.length == 7) "$label-01" else label.take(10)) }.getOrNull()
    fun number(value: Long): String = NumberFormat.getIntegerInstance(here).format(value)

    fun period(stats: ListeningStats): String {
        val from = day(stats.from) ?: return ""; val to = day(stats.to) ?: return ""
        return when (stats.period) {
            StatsPeriod.WEEK -> { val form = DateTimeFormatter.ofPattern("d MMMM", here); "${form.format(from)} \u2013 ${form.format(to)}" }
            StatsPeriod.MONTH -> DateTimeFormatter.ofPattern("LLLL yyyy", here).format(from).replaceFirstChar { it.titlecase(here) }
            StatsPeriod.YEAR -> from.year.toString()
        }
    }

    fun short(label: String, period: StatsPeriod): String {
        val day = day(label) ?: return label
        return when (period) { StatsPeriod.WEEK -> day.dayOfWeek.getDisplayName(DayText.SHORT_STANDALONE, here); StatsPeriod.MONTH -> day.dayOfMonth.toString(); StatsPeriod.YEAR -> day.month.getDisplayName(DayText.SHORT_STANDALONE, here).trimEnd('.').take(3) }
    }

    fun long(label: String, period: StatsPeriod): String {
        val day = day(label) ?: return label
        return when (period) {
            StatsPeriod.WEEK -> day.dayOfWeek.getDisplayName(DayText.FULL_STANDALONE, here)
            StatsPeriod.MONTH -> DateTimeFormatter.ofPattern("d MMMM", here).format(day)
            StatsPeriod.YEAR -> day.month.getDisplayName(DayText.FULL_STANDALONE, here)
        }.replaceFirstChar { it.titlecase(here) }
    }
}

/** An artist's face in the stats: the cover of their song that was heard the most. */
fun ListeningStats.coverOf(artist: String) = songs.firstOrNull { it.item.artists.firstOrNull().equals(artist, true) }?.item?.picture.orEmpty()

private enum class Slide { INTRO, MINUTES, ARTIST, SONGS, ARTISTS, DAY, SUMMARY }
private const val SLIDE = 4600
private val FACE = 240.dp

private fun big(size: Int) = TextStyle(fontFamily = Look.Face.rounded.family, fontSize = size.sp, lineHeight = (size * 1.1f).sp, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold, letterSpacing = (-size * 0.02f).sp)

/** The story of a week, a month or a year: a few seconds a page. A tap goes on, a tap at the left goes back, holding it stops the time, a pull down closes it. */
@Composable
fun WrappedPage(stats: ListeningStats, close: () -> Unit) {
    val slides = remember(stats) {
        buildList {
            add(Slide.INTRO); add(Slide.MINUTES)
            if (stats.artists.isNotEmpty()) add(Slide.ARTIST)
            if (stats.songs.isNotEmpty()) add(Slide.SONGS)
            if (stats.artists.size > 1) add(Slide.ARTISTS)
            if (stats.days.count { it.seconds > 0 } > 1) add(Slide.DAY)
            add(Slide.SUMMARY)
        }
    }
    var at by remember { mutableIntStateOf(0) }
    var held by remember { mutableStateOf(false) }
    val time = remember { Animatable(0f) }
    val pull = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    val leave by rememberUpdatedState(close)
    var fresh by remember { mutableIntStateOf(-1) }
    fun step(way: Int) { val next = at + way; if (next >= slides.size) leave() else if (next >= 0) at = next else fresh = -1 }
    LaunchedEffect(at, held) {
        if (fresh != at) { time.snapTo(0f); fresh = at }
        if (held) return@LaunchedEffect
        time.animateTo(1f, tween(((1f - time.value) * SLIDE).toInt(), easing = LinearEasing))
        if (at < slides.lastIndex) at++
    }
    BackHandler { close() }
    // The large cover is ready before its page comes.
    val big = with(LocalDensity.current) { FACE.roundToPx() }.let { (it + 47) / 48 * 48 }
    LaunchedEffect(stats) { stats.artists.firstOrNull()?.let { stats.coverOf(it.name) }?.takeIf { it.isNotEmpty() }?.let { Covers.get(it, big) } }
    val bright by animateColorAsState(PAIRS[at % PAIRS.size].first, tween(600), label = "bright")
    val dark by animateColorAsState(PAIRS[at % PAIRS.size].second, tween(600), label = "dark")
    CompositionLocalProvider(LocalFace provides Look.Face.rounded.family) {
        Box(
            Modifier.fillMaxSize().graphicsLayer { translationY = pull.value; val s = 1f - pull.value / size.height * 0.2f; scaleX = s; scaleY = s; shape = RoundedCornerShape(if (pull.value > 0) 30.dp else 0.dp); clip = pull.value > 0 }
                .drawBehind {
                    drawRect(Brush.linearGradient(0f to bright, 0.55f to dark, 1f to Color(0xFF05050A), start = Offset.Zero, end = Offset(size.width * 0.6f, size.height)))
                    drawCircle(Brush.radialGradient(listOf(bright.copy(alpha = 0.55f), Color.Transparent), Offset(size.width * 0.15f, size.height * 0.2f), size.width * 0.8f), size.width * 0.8f, Offset(size.width * 0.15f, size.height * 0.2f))
                    drawCircle(Brush.radialGradient(listOf(Color(0x1FFFFFFF), Color.Transparent), Offset(size.width * 0.9f, size.height * 0.62f), size.width * 0.7f), size.width * 0.7f, Offset(size.width * 0.9f, size.height * 0.62f))
                }
                .pointerInput(slides) {
                    detectTapGestures(onPress = { val hold = scope.launch { kotlinx.coroutines.delay(220); held = true }; tryAwaitRelease(); hold.cancel(); held = false }, onLongPress = { }) { place -> step(if (place.x < size.width * 0.28f) -1 else 1) }
                }
                .pointerInput(Unit) {
                    detectVerticalDragGestures(onDragEnd = { if (pull.value > size.height * 0.16f) leave() else scope.launch { pull.animateTo(0f, tween(260)) } }, onDragCancel = { scope.launch { pull.animateTo(0f) } }) { change, delta -> change.consume(); scope.launch { pull.snapTo((pull.value + delta).coerceAtLeast(0f)) } }
                }
                .statusBarsPadding().navigationBarsPadding(),
            Alignment.TopCenter,
        ) {
            Column(Modifier.fillMaxHeight().widthIn(max = 560.dp).fillMaxWidth()) {
                Row(Modifier.fillMaxWidth().padding(horizontal = 18.dp, vertical = 12.dp), Arrangement.spacedBy(5.dp)) {
                    for (place in slides.indices) Canvas(Modifier.weight(1f).height(4.dp)) {
                        val y = size.height / 2
                        drawLine(Color(0x47FFFFFF), Offset(y, y), Offset(size.width - y, y), size.height, StrokeCap.Round)
                        val part = if (place < at) 1f else if (place == at) time.value else 0f
                        if (part > 0f) drawLine(Color.White, Offset(y, y), Offset(y + (size.width - y * 2) * part, y), size.height, StrokeCap.Round)
                    }
                }
                AnimatedContent(at, Modifier.weight(1f).fillMaxWidth(), transitionSpec = { (slideInHorizontally(tween(420, easing = FastOutSlowInEasing)) { it / 3 } + fadeIn(tween(300))) togetherWith fadeOut(tween(180)) }, contentAlignment = Alignment.Center, label = "slide") { place ->
                    // A page that leaves keeps its end, not the start of the next one.
                    val clock = remember(place) { derivedStateOf { if (place == at && fresh == at) time.value else if (place < at) 1f else 0f } }
                    Box(Modifier.fillMaxSize().padding(horizontal = 26.dp), Alignment.Center) { Page(slides[place.coerceAtMost(slides.lastIndex)], stats, clock) }
                }
                Words("Devil Wrapped", Type.small, Modifier.align(Alignment.CenterHorizontally).padding(bottom = 16.dp), Ink.soft)
            }
        }
    }
}

@Composable
private fun Brow(text: String) = Words(text.uppercase(), Type.key.copy(letterSpacing = 1.2.sp), color = Color(0xD9FFFFFF))

@Composable
private fun Large(text: String, size: Int, align: TextAlign = TextAlign.Center, lines: Int = 1) =
    BasicText(text, Modifier.fillMaxWidth(), style = big(size).copy(color = Color.White, textAlign = align), maxLines = lines, autoSize = TextAutoSize.StepBased(minFontSize = 22.sp, maxFontSize = size.sp, stepSize = 2.sp))

/** The number rises over the first part of its page and lands softly. */
private fun counted(value: Double, part: Float) = (value * (1 - (1 - (part / 0.45).coerceIn(0.0, 1.0)).pow(3))).roundToInt().toLong()

@Composable
private fun Page(slide: Slide, stats: ListeningStats, time: State<Float>) {
    @Composable fun after(from: Float, content: @Composable () -> Unit) = Box(Modifier.graphicsLayer { compositingStrategy = CompositingStrategy.ModulateAlpha; val part = ((time.value - from) / 0.09f).coerceIn(0f, 1f); alpha = part; translationY = (1 - part) * (1 - part) * 26.dp.toPx() }) { content() }
    when (slide) {
        Slide.INTRO -> Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
            Brow(t("in Devil Music"))
            Large("Wrapped", 66)
            val word = when (stats.period) { StatsPeriod.WEEK -> t("Week"); StatsPeriod.MONTH -> t("Month"); StatsPeriod.YEAR -> t("Year") }
            BasicText(word, Modifier.fillMaxWidth(), style = big(76).copy(color = Color.White, textAlign = TextAlign.Center, drawStyle = androidx.compose.ui.graphics.drawscope.Stroke(5f)), maxLines = 1, autoSize = TextAutoSize.StepBased(minFontSize = 30.sp, maxFontSize = 76.sp, stepSize = 2.sp))
            Words(Dates.period(stats), Type.shelf, color = Ink.soft)
        }
        Slide.MINUTES -> Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            Brow(t("You listened for"))
            val now by remember { derivedStateOf { counted(stats.minutes.toDouble(), time.value) } }
            Large(Dates.number(now), 104)
            Words(t("minutes"), big(32))
            Words(t("%lld listens", stats.plays.toLong()), Type.shelf, Modifier.padding(top = 16.dp), Ink.soft)
            if (stats.minutes.toLong() >= 60) Words(t("That is about %lld hours of music", (stats.minutes.toDouble() / 60).roundToInt().toLong()), Type.body, color = Ink.soft)
        }
        Slide.ARTIST -> stats.artists.first().let { top ->
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(18.dp), Alignment.CenterHorizontally) {
                Brow(t("Your top artist"))
                Cover(stats.coverOf(top.name), FACE, shape = CircleShape, sign = Signs.person)
                Large(top.name, 46, lines = 2)
                Words(t("%lld minutes together", (top.seconds / 60).toLong()), Type.shelf, color = Ink.soft)
            }
        }
        Slide.SONGS -> Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(15.dp)) {
            Brow(t("Your top songs"))
            stats.songs.take(5).forEachIndexed { place, one ->
                after(0.05f + place * 0.07f) {
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                        Words("${place + 1}", big(34), Modifier.width(30.dp))
                        Cover(one.item.picture, 62.dp, shape = RoundedCornerShape(12.dp))
                        Column(Modifier.weight(1f)) { Words(one.item.title, Type.shelf); Words(one.item.artistLine, Type.body, color = Ink.soft) }
                    }
                }
            }
        }
        Slide.ARTISTS -> Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(18.dp)) {
            Brow(t("Your top artists"))
            val most = stats.artists.maxOf { it.seconds }.coerceAtLeast(1.0)
            stats.artists.take(5).forEachIndexed { place, artist ->
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(14.dp)) {
                    Words("${place + 1}", big(34), Modifier.width(30.dp))
                    Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
                        Words(artist.name, Type.shelf)
                        Canvas(Modifier.fillMaxWidth().height(8.dp)) {
                            val part = ((time.value - 0.12f - place * 0.07f) / 0.35f).coerceIn(0f, 1f); val y = size.height / 2
                            val long = (size.width - size.height) * (artist.seconds / most).toFloat() * (1 - (1 - part) * (1 - part))
                            drawLine(Color.White, Offset(y, y), Offset(y + long, y), size.height, StrokeCap.Round)
                        }
                        Words(t("%lld min", (artist.seconds / 60).toLong()), Type.small, color = Ink.soft)
                    }
                }
            }
        }
        Slide.DAY -> {
            val best = stats.days.maxBy { it.seconds }
            val shown = if (stats.period == StatsPeriod.WEEK) stats.days.takeLast(7) else if (stats.period == StatsPeriod.YEAR) stats.days.takeLast(12) else stats.days
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                Brow(if (stats.period == StatsPeriod.YEAR) t("Your biggest month") else t("Your biggest day"))
                Large(Dates.long(best.label, stats.period), 54)
                val now by remember { derivedStateOf { counted(best.seconds / 60, time.value) } }
                Words(t("%lld minutes of music", now), Type.shelf, color = Ink.soft)
                DayBars(shown.map { it.label to it.seconds }, best.label, stats.period, Modifier.padding(top = 22.dp).height(220.dp), Color.White, Color(0x59FFFFFF)) { place -> ((time.value - 0.12f - place * 0.012f) / 0.3f).coerceIn(0f, 1f) }
            }
        }
        Slide.SUMMARY -> Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(30.dp)).background(Color(0x8C0A0A12)).border(1.dp, Color(0x2EFFFFFF), RoundedCornerShape(30.dp)).padding(24.dp), Arrangement.spacedBy(14.dp)) {
            Brow("Devil Wrapped")
            Words(Dates.period(stats), Type.body, color = Ink.soft)
            Row { stats.songs.take(3).forEachIndexed { place, one -> Cover(one.item.picture, 92.dp, Modifier.offset(x = (-18 * place).dp).zIndex(3f - place), RoundedCornerShape(16.dp)) } }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) { Words(Dates.number(stats.minutes.toLong()), big(52)); Words(t("minutes"), Type.shelf, Modifier.padding(bottom = 10.dp)) }
            stats.artists.firstOrNull()?.let { Words(t("Top artist: %@", it.name), Type.shelf, lines = 2) }
            stats.songs.take(3).forEachIndexed { place, one -> Words("${place + 1}. ${one.item.title}", Type.row) }
        }
    }
}

/** The listening of each day as bars with their names under them. */
@Composable
fun DayBars(days: List<Pair<String, Double>>, best: String, period: StatsPeriod, modifier: Modifier, bright: Color, calm: Color, grown: (Int) -> Float = { 1f }) {
    val most = days.maxOfOrNull { it.second }?.coerceAtLeast(1.0) ?: 1.0
    BoxWithConstraints(modifier.fillMaxWidth()) {
        // A month has no room for every number.
        val every = if (days.size > 14) 5 else 1
        Row(Modifier.fillMaxSize(), Arrangement.spacedBy(if (days.size > 14) 3.dp else 8.dp)) {
            days.forEachIndexed { place, (label, seconds) ->
                Column(Modifier.weight(1f).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Canvas(Modifier.weight(1f).fillMaxWidth()) {
                        val part = grown(place)
                        val high = (size.height * (seconds / most).toFloat() * (1 - (1 - part) * (1 - part))).coerceAtLeast(5.dp.toPx())
                        drawRoundRect(if (label == best) bright else calm, Offset(0f, size.height - high), androidx.compose.ui.geometry.Size(size.width, high), androidx.compose.ui.geometry.CornerRadius(minOf(6.dp.toPx(), size.width / 2)))
                    }
                    Box(Modifier.height(20.dp), Alignment.BottomCenter) { if (place % every == 0) BasicText(Dates.short(label, period), style = Type.tiny.copy(color = Ink.soft), maxLines = 1, softWrap = false, modifier = Modifier.graphicsLayer { clip = false }) }
                }
            }
        }
    }
}
