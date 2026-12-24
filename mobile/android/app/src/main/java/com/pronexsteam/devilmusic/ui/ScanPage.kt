package com.pronexsteam.devilmusic.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.util.Log
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.camera.view.PreviewView
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.MultiFormatReader
import com.google.zxing.NotFoundException
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.Core
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import java.util.concurrent.Executors

/** A page over everything: a cross, a name, and what is in the middle. */
@Composable
fun OverPage(title: String, close: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    BackHandler { close() }
    Column(Modifier.fillMaxSize().background(Ink.night).statusBarsPadding().navigationBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(start = 6.dp, end = 52.dp, top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            SignKey(Signs.close, t("Close"), size = 20.dp, onClick = close)
            Words(title, Type.shelf, Modifier.weight(1f), align = TextAlign.Center)
        }
        Column(Modifier.fillMaxWidth().weight(1f).padding(horizontal = 28.dp), Arrangement.spacedBy(20.dp, Alignment.CenterVertically), Alignment.CenterHorizontally, content)
    }
}

private sealed interface Stage { data object Camera : Stage; data object Denied : Stage; data class Asked(val link: String, val host: String) : Stage; data object Going : Stage; data class Done(val text: String) : Stage; data class Failed(val text: String) : Stage }

/**
 * The computer's likes and playlists here, and this phone's there, over the home network. Nothing is replaced on either
 * side. A code read in the app is used at once; one that came from outside, a link on a page for example, is asked about.
 */
@Composable
fun ScanPage(link: String?, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf<Stage?>(link?.let { Stage.Asked(it, Uri.parse(it).getQueryParameter("host").orEmpty()) }) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { yes -> step = if (yes) Stage.Camera else Stage.Denied }
    fun look() { if (context.checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) step = Stage.Camera else ask.launch(Manifest.permission.CAMERA) }
    LaunchedEffect(Unit) { if (step == null) look() }
    fun sync(code: String) {
        if (step == Stage.Going) return
        step = Stage.Going
        scope.launch {
            step = try {
                val got = Library.meet(code)
                Stage.Done(t("Synced. From the computer: %lld liked songs, %lld playlists, %lld albums and artists. Your liked songs and playlists were added there.", got.receivedLiked.toLong(), got.receivedPlaylists.toLong(), got.receivedCollections.toLong()))
            } catch (error: Exception) { if (error is CancellationException) throw error; Stage.Failed(Core.words(error)) }
        }
    }
    OverPage(t("Sync with Computer"), close) {
        AnimatedContent(step, transitionSpec = { fadeIn(tween(220, 60)) togetherWith fadeOut(tween(120)) }, contentAlignment = Alignment.Center, label = "sync") { now ->
            Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(22.dp), Alignment.CenterHorizontally) {
                when (now) {
                    null -> Ring(null, size = 30.dp, color = Ink.soft)
                    Stage.Camera -> {
                        Box(Modifier.widthIn(max = 380.dp).fillMaxWidth().aspectRatio(1f).clip(RoundedCornerShape(28.dp)).background(Ink.raised).border(1.dp, Color(0x40FFFFFF), RoundedCornerShape(28.dp))) { Eye { sync(it) } }
                        Said(t("On the computer, open Library in Devil Music and press \u201CSync with iPhone\u201D: the code is the same for Android. Then point the camera at it. Both must be on the same Wi-Fi."))
                    }
                    Stage.Denied -> {
                        Sign(Signs.photo, size = 46.dp, color = Ink.faint)
                        Said(t("Devil Music needs the camera to read the code. Allow it in the phone's settings, or open the code with the Camera app."))
                        Capsule(t("Open Settings")) { context.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) }
                    }
                    is Stage.Asked -> {
                        Sign(Signs.phone, size = 46.dp, color = Ink.soft)
                        Said(t("Share likes and playlists with the computer at %@? Go on only if this is your code.", now.host))
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { Capsule(t("Sync Library"), main = true) { sync(now.link) }; Capsule(t("Cancel"), onClick = close) }
                    }
                    Stage.Going -> { Ring(null, size = 34.dp); Said(t("Syncing with your computer\u2026")) }
                    is Stage.Done -> { Sign(Signs.done1, size = 56.dp, color = Ink.alive); Said(now.text); Capsule(t("Done"), main = true, onClick = close) }
                    is Stage.Failed -> { Sign(Signs.phone, size = 46.dp, color = Ink.faint); Said(now.text); Capsule(t("Scan Again")) { look() } }
                }
            }
        }
    }
}

@Composable
private fun Said(text: String) = Words(text, Type.body, Modifier.widthIn(max = 420.dp), Ink.soft, 8, TextAlign.Center)

/** The camera, looking for a Devil Music code; the first one it sees ends the search. */
@Composable
private fun Eye(onCode: (String) -> Unit) {
    val owner = LocalLifecycleOwner.current
    val found by rememberUpdatedState(onCode)
    val lane = remember { Executors.newSingleThreadExecutor() }
    var camera by remember { mutableStateOf<ProcessCameraProvider?>(null) }
    var view by remember { mutableStateOf<PreviewView?>(null) }
    DisposableEffect(Unit) { onDispose { camera?.unbindAll(); lane.shutdown() } }
    LaunchedEffect(view) {
        val screen = view ?: return@LaunchedEffect
        try {
            val provider = ProcessCameraProvider.awaitInstance(screen.context).also { camera = it }
            val picture = Preview.Builder().build().also { it.surfaceProvider = screen.surfaceProvider }
            val reader = MultiFormatReader().apply { setHints(mapOf(DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.QR_CODE), DecodeHintType.TRY_HARDER to true)) }
            var over = false
            val eyes = ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
            eyes.setAnalyzer(lane) { image ->
                val text = if (over) null else image.use { read(it, reader) }
                if (over) image.close()
                if (text != null && text.startsWith("devilmusic://sync")) { over = true; DevilApp.scope.launch { found(text) } }
            }
            provider.unbindAll()
            val back = if (provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)) CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
            provider.bindToLifecycle(owner, back, picture, eyes)
        } catch (error: Exception) { if (error is CancellationException) throw error; Log.w(DevilApp.TAG, "camera: ${error.message}") }
    }
    AndroidView({ PreviewView(it).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE; scaleType = PreviewView.ScaleType.FILL_CENTER; view = this } }, Modifier.fillMaxSize())
}

private fun read(image: ImageProxy, reader: MultiFormatReader): String? {
    val light = image.planes[0]
    val row = light.rowStride
    val data = ByteArray(light.buffer.remaining()).also { light.buffer.get(it) }
    if (data.size < row * (image.height - 1) + image.width) return null
    val full = if (data.size >= row * image.height) data else data.copyOf(row * image.height)
    return codeIn(full, row, image.width, image.height, reader)
}

/** The text of the code in a grey picture, dark on light or light on dark. */
fun codeIn(grey: ByteArray, row: Int, width: Int, height: Int, reader: MultiFormatReader): String? {
    val source = PlanarYUVLuminanceSource(grey, row, height, 0, 0, width, height, false)
    for (look in listOf(source, source.invert())) try { return reader.decodeWithState(BinaryBitmap(HybridBinarizer(look))).text } catch (_: NotFoundException) { } finally { reader.reset() }
    return null
}
