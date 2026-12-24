package com.pronexsteam.devilmusic.player

import android.net.Uri
import android.util.Log
import android.view.Surface
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.media3.common.C
import androidx.media3.common.MediaItem as MediaSource
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.VideoSize
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.MainActivity
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Look
import com.pronexsteam.devilmusic.data.Looks
import com.pronexsteam.devilmusic.t
import com.pronexsteam.devilmusic.ui.Nav
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.abs

/** Pictures share one screen: whoever drew last shows it, and when that one goes the one before gets it back. */
private class Screens(private val player: () -> ExoPlayer?) {
    private val all = ArrayList<Surface>()
    val top: Surface? get() = all.lastOrNull()
    fun add(surface: Surface) { all.remove(surface); all += surface; player()?.setVideoSurface(surface) }
    fun remove(surface: Surface) { all.remove(surface); player()?.setVideoSurface(top) }
}

/**
 * The song's music video in the full player: the picture only, without sound, while the song goes on from its own
 * stream. It comes from YouTube's HLS playlist; when that fails, from the MP4 the core's relay gives.
 *
 * The picture follows the sound's clock: a small difference is made up by a slightly other speed, which nobody sees, a
 * large one by a jump. It rests while nobody can see it.
 */
@OptIn(UnstableApi::class)
object Clip {
    /** The listener wants the video. It stays so from song to song; a song without one shows its cover. */
    var on by mutableStateOf(false)
        private set
    /** The first picture is there. Until then the cover stays. */
    var ready by mutableStateOf(false)
        private set
    /** Whether the song on the screen has a video; null while that is not known. */
    var has by mutableStateOf<Boolean?>(null)
        private set
    /** A short word why there is no picture. */
    var hint by mutableStateOf<String?>(null)
        private set
    /** Width to height. */
    var shape by mutableFloatStateOf(16f / 9)
        private set
    val waiting get() = on && !ready && has != false && !failed
    private var failed by mutableStateOf(false)

    private var player: ExoPlayer? = null
    private val screens = Screens { player }
    private var song: String? = null
    private var video: String? = null
    private var relay: String? = null
    private var fallback = false
    private var seen = false
    private var jumped = 0L
    /** The videos found in this session, by song (null: it has none). */
    private val found = HashMap<String, String?>()
    private var work: Job? = null
    private var following: Job? = null
    private var telling: Job? = null

    fun show(surface: Surface) = screens.add(surface)
    fun hide(surface: Surface) = screens.remove(surface)

    /** The full player shows this song: does it have a video? Asked only for a song the listener stays on. */
    suspend fun look(item: Track) {
        if (!item.isStreamable) { has = false; return }
        if (item.id in found) { has = found[item.id] != null; return }
        has = null
        delay(600)
        try { find(item) } catch (error: Exception) { if (error is CancellationException) throw error }
    }

    private suspend fun find(item: Track): String? {
        val id = if (item.id in found) found[item.id] else Core.clip(item).also { found[item.id] = it }
        if (Playback.current?.id == item.id) has = id != null
        return id
    }

    fun choose(video: Boolean) {
        if (video == on) return
        on = video
        if (!video) { following?.cancel(); drop(); song = null; if (Nav.over == com.pronexsteam.devilmusic.ui.Over.Clip) Nav.over = null; return }
        following = DevilApp.scope.launch {
            launch { snapshotFlow { Playback.current?.takeIf { it.isPlayable } }.collectLatest { item -> if (item != null && item.id != song) load(item) } }
            // Play, pause, speed and every jump of the song count at once.
            launch { snapshotFlow { Triple(Playback.isPlaying, Playback.speed, Playback.jumps) }.collect { match(jump = true) } }
            while (isActive) { delay(250); match(jump = false) }
        }
    }

    /** The player opened or closed, the app came or went. */
    fun see() {
        val now = Nav.player && MainActivity.onScreen
        if (now == seen) return
        seen = now
        match(jump = true)
    }

    private fun load(item: Track) {
        work?.cancel()
        drop()
        song = item.id
        work = DevilApp.scope.launch {
            try {
                val id = if (item.isStreamable) find(item) else null
                if (id == null) { has = false; return@launch say(t("No video for this song")) }
                video = id
                val clip = clipStream(id, 720u)
                if (song != item.id) { clip.url?.let { releaseClip(it) }; return@launch }
                val list = clip.hlsUrl
                if (list != null) play(MediaSource.Builder().setUri(list).setMimeType(MimeTypes.APPLICATION_M3U8).build(), clip.userAgent)
                else clip.url?.let { file(it) } ?: broken("no address")
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                failed = true
                say(Core.words(error))
            }
        }
    }

    private fun file(address: String) { relay = address; fallback = true; play(MediaSource.fromUri(Uri.parse(address)), null) }

    private fun play(source: MediaSource, agent: String?) {
        player?.release()
        ready = false; failed = false
        val app = DevilApp.app
        val web = DefaultHttpDataSource.Factory().apply { if (!agent.isNullOrEmpty()) setUserAgent(agent) }
        val made = ExoPlayer.Builder(app).setMediaSourceFactory(DefaultMediaSourceFactory(web)).build()
        player = made
        made.trackSelectionParameters = made.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true).setMaxVideoSize(1280, 1280).build()
        made.volume = 0f
        made.addListener(object : Player.Listener {
            override fun onRenderedFirstFrame() { if (player === made) ready = true }
            override fun onVideoSizeChanged(size: VideoSize) { if (player === made && size.width > 0 && size.height > 0) shape = size.width * size.pixelWidthHeightRatio / size.height }
            override fun onPlayerError(error: PlaybackException) { if (player === made) broken(error.errorCodeName) }
        })
        made.setVideoSurface(screens.top)
        made.setMediaItem(source, (Playback.position * 1000).toLong())
        made.prepare()
        jumped = System.currentTimeMillis()
        match(jump = false)
        // A list that never gets ready is a failure too.
        DevilApp.scope.launch { delay(15_000); if (player === made && made.playbackState == Player.STATE_BUFFERING && !ready && seen) broken("not ready after 15 s") }
    }

    /** The playlist failed: the MP4 from the sources that are already known. That one failed too: the cover, and why. */
    private fun broken(reason: String) {
        Log.w(DevilApp.TAG, "video ${if (fallback) "file" else "list"}: $reason")
        val id = video
        val address = if (fallback || id == null) null else runCatching { clipFallback(id)?.url }.getOrNull()
        if (address != null) return file(address)
        release()
        failed = true
        say(t("The video could not be shown"))
    }

    private fun match(jump: Boolean) {
        val player = player ?: return
        val going = seen && Playback.isPlaying && Playback.phase == Playback.Phase.Ready
        if (player.playWhenReady != going) player.playWhenReady = going
        if (!seen || Playback.phase != Playback.Phase.Ready) return
        val behind = Playback.position - player.currentPosition / 1000.0
        val now = System.currentTimeMillis()
        if (jump && abs(behind) > 0.3 || abs(behind) > 1 && player.playbackState == Player.STATE_READY && now - jumped > 2000) {
            jumped = now
            player.seekTo((Playback.position * 1000).toLong())
        }
        val catching = if (abs(behind) in 0.04..1.0) (behind * 0.5).coerceIn(-0.12, 0.12) else 0.0
        val rate = (Playback.speed * (1 + catching)).toFloat()
        if (abs(player.playbackParameters.speed - rate) > 0.004f) player.playbackParameters = PlaybackParameters(rate)
    }

    private fun say(text: String) {
        telling?.cancel()
        hint = text
        telling = DevilApp.scope.launch { delay(2600); hint = null }
    }

    private fun release() {
        player?.release(); player = null
        relay?.let { runCatching { releaseClip(it) } }; relay = null
        ready = false
    }

    private fun drop() { work?.cancel(); release(); video = null; fallback = false; failed = false }
}

/** The song's Canvas: a short film without sound that goes round, from a file the core fetches once. Only for a look that shows it. */
@OptIn(UnstableApi::class)
object Motion {
    var ready by mutableStateOf(false)
        private set
    var shape by mutableFloatStateOf(9f / 16)
        private set
    private var player: ExoPlayer? = null
    private val screens = Screens { player }
    private var song: String? = null

    fun show(surface: Surface) = screens.add(surface)
    fun hide(surface: Surface) = screens.remove(surface)

    /** Runs while the full player is open: finds the film of each song, and lets it go when the look is another. */
    suspend fun follow() {
        try {
            snapshotFlow { Playback.current?.takeIf { Looks.now.background == Look.Back.canvas } }.collectLatest { item ->
                if (item?.id == song) return@collectLatest
                drop()
                if (item == null || item.kind != ItemKind.SONG) return@collectLatest
                delay(300)
                val file = try { canvasFile(item.title, item.artists.firstOrNull() ?: item.artistLine, item.albumName) } catch (error: Exception) { if (error is CancellationException) throw error; null }
                song = item.id
                if (file != null) play(file)
            }
        } finally { drop() }
    }

    fun see() { player?.playWhenReady = Nav.player && MainActivity.onScreen }

    private fun play(file: String) {
        val made = ExoPlayer.Builder(DevilApp.app).build()
        player = made
        made.trackSelectionParameters = made.trackSelectionParameters.buildUpon().setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true).build()
        made.volume = 0f
        made.repeatMode = Player.REPEAT_MODE_ONE
        made.addListener(object : Player.Listener {
            override fun onRenderedFirstFrame() { if (player === made) ready = true }
            override fun onVideoSizeChanged(size: VideoSize) { if (player === made && size.width > 0 && size.height > 0) shape = size.width * size.pixelWidthHeightRatio / size.height }
            override fun onPlayerError(error: PlaybackException) { if (player === made) { Log.w(DevilApp.TAG, "canvas: ${error.errorCodeName}"); drop() } }
        })
        made.setVideoSurface(screens.top)
        made.setMediaItem(MediaSource.fromUri(Uri.fromFile(java.io.File(file))))
        made.prepare()
        see()
    }

    private fun drop() { player?.release(); player = null; ready = false; song = null }
}
