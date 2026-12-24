package com.pronexsteam.devilmusic.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.pronexsteam.devilmusic.data.Ear
import com.pronexsteam.devilmusic.t

/** "What's playing?": the phone listens for a few seconds and names the song. */
@Composable
fun ListenPage(close: () -> Unit) {
    val context = LocalContext.current
    var denied by remember { mutableStateOf(false) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { yes -> denied = !yes; if (yes) Ear.listen() }
    fun listen() { if (context.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) { denied = false; Ear.listen() } else ask.launch(Manifest.permission.RECORD_AUDIO) }
    LaunchedEffect(Unit) { if (Ear.state == Ear.State.Idle) listen() }
    DisposableEffect(Unit) { onDispose { Ear.stop() } }
    OverPage(t("What's Playing?"), close) {
        val state = Ear.state
        AnimatedContent(state, contentKey = { when (it) { Ear.State.Listening, Ear.State.Asking, Ear.State.Idle -> 0; else -> it } }, transitionSpec = { fadeIn(tween(280, 80)) togetherWith fadeOut(tween(150)) }, contentAlignment = Alignment.Center, label = "ear") { now ->
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
                if (denied) {
                    Sign(Signs.mic, size = 46.dp, color = Ink.faint)
                    Words(t("Devil Music needs the microphone to hear the song. The sound itself never leaves the phone."), Type.body, Modifier.widthIn(max = 420.dp), Ink.soft, 6, TextAlign.Center)
                    Capsule(t("Open Settings")) { context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) }
                } else when (now) {
                    is Ear.State.Found -> {
                        Cover(now.song.artworkUrl.orEmpty(), 232.dp, shape = RoundedCornerShape(24.dp))
                        Column(Modifier.padding(top = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                            Words(now.song.title, Type.title, lines = 2, align = TextAlign.Center)
                            Words(listOfNotNull(now.song.artist, now.song.album).filter { it.isNotEmpty() }.joinToString(" \u00B7 "), Type.body, color = Ink.soft, lines = 2, align = TextAlign.Center)
                        }
                        Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(10.dp)) {
                            Capsule(t("Find in Devil Music"), sign = Signs.search, main = true) { Ear.stop(goOn = false); Nav.search("${now.song.title} ${now.song.artist}") }
                            SignKey(Signs.mic, t("Listen Again")) { listen() }
                        }
                    }
                    Ear.State.Nothing, is Ear.State.Failed -> {
                        Sign(Signs.ear, size = 48.dp, color = Ink.faint)
                        Words((now as? Ear.State.Failed)?.message ?: t("No song recognized. Try closer to the music."), Type.body, Modifier.widthIn(max = 420.dp), Ink.soft, 6, TextAlign.Center)
                        Capsule(t("Listen Again"), sign = Signs.mic, main = true) { listen() }
                    }
                    else -> {
                        Waves()
                        Words(if (state == Ear.State.Asking) t("One moment\u2026") else t("Listening\u2026"), Type.title, Modifier.padding(top = 18.dp))
                        Words(t("Hold the phone closer to the music"), Type.body, color = Ink.soft)
                    }
                }
            }
        }
    }
}

/** Rings that go out from the ear; the louder the room, the wider the middle one. */
@Composable
private fun Waves() {
    val going = rememberInfiniteTransition(label = "waves")
    val part by going.animateFloat(0f, 1f, infiniteRepeatable(tween(2600, easing = LinearEasing)), label = "wave")
    val loud by animateFloatAsState(Ear.level, tween(140), label = "loud")
    Box(Modifier.size(260.dp), Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val small = size.minDimension * 0.24f; val large = size.minDimension / 2
            for (ring in 0..2) { val way = (part + ring / 3f) % 1f; drawCircle(Ink.alive.copy(alpha = 0.26f * (1 - way) * (1 - way)), mix(small, large, way)) }
            drawCircle(Ink.alive, small * (1f + loud * 0.28f))
        }
        Sign(Signs.ear, Modifier.graphicsLayer { val s = 1f + loud * 0.12f; scaleX = s; scaleY = s }, 50.dp)
    }
}
