package com.pronexsteam.devilmusic.ui

import android.app.Activity
import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.AndroidEmbeddedExternalSurface
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.pronexsteam.devilmusic.core.artistLine
import com.pronexsteam.devilmusic.player.Clip
import com.pronexsteam.devilmusic.player.Motion
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** A film without sound in a box: whole, or filling it. */
@Composable
private fun Film(shape: Float, fill: Boolean, modifier: Modifier, show: (android.view.Surface) -> Unit, hide: (android.view.Surface) -> Unit) = BoxWithConstraints(modifier.clipToBounds(), Alignment.Center) {
    val box = maxWidth / maxHeight
    val wide = if (fill) shape > box else shape <= box        // the height is the box's own
    val size = if (wide) Modifier.requiredSize(maxHeight * shape, maxHeight) else Modifier.requiredSize(maxWidth, maxWidth / shape)
    AndroidEmbeddedExternalSurface(size) { onSurface { surface, _, _ -> show(surface); surface.onDestroyed { hide(this) } } }
}

@Composable
fun ClipFilm(modifier: Modifier = Modifier, fill: Boolean = false) = Film(Clip.shape, fill, modifier, Clip::show, Clip::hide)

@Composable
fun CanvasFilm(modifier: Modifier = Modifier) = Film(Motion.shape, true, modifier, Motion::show, Motion::hide)

/** Song or video. It is there only when the song has a video. */
@Composable
fun ClipSwitch(modifier: Modifier = Modifier) =
    Row(modifier.height(36.dp).clip(CircleShape).background(Color(0x24FFFFFF)).padding(3.dp), verticalAlignment = Alignment.CenterVertically) {
        for (video in listOf(false, true)) {
            val on = Clip.on == video
            val light by animateFloatAsState(if (on) 1f else 0f, tween(200), label = "side")
            Box(Modifier.height(30.dp).press { Clip.choose(video) }.clip(CircleShape).background(Color.White.copy(alpha = 0.92f * light)).padding(horizontal = 16.dp).semantics { contentDescription = if (video) t("Video") else t("Song") }, Alignment.Center) {
                Words(if (video) t("Video") else t("Song"), Type.key.copy(fontSize = Type.small.fontSize), color = androidx.compose.ui.graphics.lerp(Ink.soft, Ink.night, light))
            }
        }
    }

/** The video over the whole screen, on its side when it is a wide one. A tap shows the keys, two taps fill the screen, a pull down closes it. */
@Composable
fun ClipPage(close: () -> Unit) {
    val activity = LocalActivity.current
    val scope = rememberCoroutineScope()
    var keys by remember { mutableStateOf(true) }
    var fill by remember { mutableStateOf(false) }
    val pull = remember { Animatable(0f) }
    val wide = Clip.shape > 1
    DisposableEffect(wide) { activity?.turn(wide); onDispose { } }
    DisposableEffect(Unit) { onDispose { activity?.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED; activity?.bars(true) } }
    LaunchedEffect(keys, Playback.isPlaying) { activity?.bars(keys); if (keys && Playback.isPlaying) { delay(3200); keys = false } }
    LaunchedEffect(Clip.on, Playback.current == null) { if (!Clip.on || Playback.current == null) close() }
    BackHandler { close() }
    Box(
        Modifier.fillMaxSize().graphicsLayer { translationY = pull.value; alpha = 1f - (pull.value / size.height).coerceIn(0f, 0.6f) }.background(Color.Black)
            .pointerInput(Unit) { detectTapGestures(onDoubleTap = { fill = !fill }) { keys = !keys } }
            .pointerInput(Unit) {
                detectVerticalDragGestures(onDragEnd = { if (pull.value > size.height * 0.2f) close() else scope.launch { pull.animateTo(0f, tween(220)) } }, onDragCancel = { scope.launch { pull.animateTo(0f) } }) { change, delta ->
                    change.consume(); scope.launch { pull.snapTo((pull.value + delta).coerceAtLeast(0f)) }
                }
            },
        Alignment.Center,
    ) {
        ClipFilm(Modifier.fillMaxSize().semantics { contentDescription = t("Video") }, fill)
        if (!Clip.ready) Playback.softCover?.let { SoftCover(it, Modifier.fillMaxSize()) }
        if (Clip.waiting) Ring(null, size = 34.dp)
        AnimatedVisibility(keys, enter = fadeIn(tween(180)), exit = fadeOut(tween(260))) {
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color(0xB3000000), 0.3f to Color.Transparent, 0.6f to Color.Transparent, 1f to Color(0xCC000000)))) {
                Row(Modifier.align(Alignment.TopStart).fillMaxWidth().safeDrawingPadding().padding(8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    SignKey(Signs.left, t("Close"), Modifier.graphicsLayer { rotationZ = -90f }, onClick = close)
                    Column(Modifier.weight(1f)) { Words(Playback.current?.title.orEmpty(), Type.row); Words(Playback.current?.artistLine.orEmpty(), Type.small, color = Ink.soft) }
                    SignKey(Signs.grow, t("Fill the Screen")) { fill = !fill }
                }
                Row(Modifier.align(Alignment.Center), Arrangement.spacedBy(34.dp), Alignment.CenterVertically) {
                    SignKey(Signs.back, t("Previous Song"), size = 36.dp, place = 64.dp) { Playback.previous(); keys = true }
                    PlaySign(76.dp, 46.dp)
                    SignKey(Signs.next, t("Next Song"), size = 36.dp, place = 64.dp, enabled = Playback.hasNext) { Playback.next(); keys = true }
                }
                Progress(Modifier.align(Alignment.BottomCenter).safeDrawingPadding().widthIn(max = 900.dp).padding(horizontal = 24.dp, vertical = 10.dp))
            }
        }
    }
}

private fun Activity.turn(wide: Boolean) { requestedOrientation = if (wide) ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE else ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED }

private fun Activity.bars(on: Boolean) = WindowCompat.getInsetsController(window, window.decorView).run {
    systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
    if (on) show(WindowInsetsCompat.Type.systemBars()) else hide(WindowInsetsCompat.Type.systemBars())
}
