package com.pronexsteam.devilmusic.player

import android.content.ComponentName
import android.content.Context
import android.graphics.Bitmap
import android.media.AudioAttributes as SystemAudio
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem as MediaSource
import androidx.media3.common.PlaybackException
import androidx.media3.common.PlaybackParameters
import androidx.media3.common.Player
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.*
import com.pronexsteam.devilmusic.data.Covers
import com.pronexsteam.devilmusic.data.Downloads
import com.pronexsteam.devilmusic.data.Library
import com.pronexsteam.devilmusic.data.LocalFiles
import com.pronexsteam.devilmusic.data.Settings
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * The queue and the sound. A song plays from its saved file when it is downloaded, otherwise from the core's relay on
 * this phone (http://127.0.0.1:port/token). The shade, the lock screen and headphones see it through `SessionPlayer`.
 *
 * Two players ("decks") take turns for crossfades and DJ mixes: the next song is prepared ahead (the core preloads it at
 * its background pace), starts on the idle deck, the two volumes cross, and the decks swap.
 *
 * When a song fails it is asked for once more with `refresh` (a new link, under the core's rules: during YouTube's
 * cooldown the core refuses at once without a request). After that the error is shown and the player moves on, at most
 * three songs in a row. Everything here runs on the main thread.
 */
@OptIn(UnstableApi::class)
object Playback {
    sealed interface Phase { data object Idle : Phase; data object Loading : Phase; data object Ready : Phase; data class Failed(val message: String) : Phase }
    enum class Repeat { OFF, ALL, ONE }
    enum class Shuffle { OFF, ON, SMART }
    sealed interface Sleep { data object Off : Sleep; data class At(val end: Long) : Sleep; data object EndOfSong : Sleep }
    sealed interface Words { data object Idle : Words; data object Loading : Words; data class Loaded(val lyrics: Lyrics) : Words; data object Missing : Words; data object Failed : Words }

    var queue by mutableStateOf<List<Track>>(emptyList()); private set
    var index by mutableIntStateOf(0); private set
    var phase by mutableStateOf<Phase>(Phase.Idle); private set
    var isPlaying by mutableStateOf(false); private set
    var length by mutableDoubleStateOf(0.0); private set
    /** Counts every jump of the position (seek, new song, pause), so the clocks on screen start again from it. */
    var jumps by mutableIntStateOf(0); private set
    var repeat by mutableStateOf(Repeat.OFF); private set
    var shuffle by mutableStateOf(Shuffle.OFF); private set
    var speed by mutableDoubleStateOf(1.0); private set
    var sleep by mutableStateOf<Sleep>(Sleep.Off); private set
    var words by mutableStateOf<Words>(Words.Idle); internal set
    var offline by mutableStateOf(false); private set
    /** A short line under the title while the player moves on from a song that could not play. */
    var notice by mutableStateOf<String?>(null); private set
    var cover by mutableStateOf<Bitmap?>(null); private set
    /** The cover out of focus, for the look that is lit by it. */
    var softCover by mutableStateOf<Bitmap?>(null); private set
    var colours by mutableStateOf<List<Int>>(emptyList()); private set

    val current: Track? get() = queue.getOrNull(index)
    val upNext: List<Track> get() = if (queue.size > index + 1) queue.subList(index + 1, queue.size) else emptyList()
    val hasNext: Boolean get() = index + 1 < queue.size || (repeat == Repeat.ALL && queue.isNotEmpty())

    /** The position now, in seconds: read by whoever draws, never published on a timer. */
    val position: Double get() = if (phase == Phase.Ready) deck.currentPosition / 1000.0 else startAt

    fun isRecommendation(item: Track) = shuffle == Shuffle.SMART && smart.isRecommendation(item.id)

    private const val TAG = DevilApp.TAG
    private lateinit var context: Context
    private lateinit var deck: ExoPlayer
    private lateinit var spare: ExoPlayer
    private lateinit var store: File
    private var controller: ListenableFuture<MediaController>? = null
    /** Told about every change the shade and the headphones should see. */
    var onChange: () -> Unit = {}

    /** Names the current selection; work for an older one is dropped when it finishes. */
    private var token = UUID.randomUUID()
    private var loading: Job? = null
    private var reading: Job? = null
    private var painting: Job? = null
    private var fading: Job? = null
    private var ticking: Job? = null
    private var sleeping: Job? = null
    private var saving: Job? = null
    /** Whether the listener wants sound: a song that is still loading starts only then. */
    private var wanted = false
    private var refreshed = false
    private var failuresInRow = 0
    private var startAt = 0.0
    private var listening: Track? = null
    private var furthest = 0.0
    private var address: String? = null
    private var sleepFactor = 1f

    private class Prepared(val song: Track, val address: String, val offline: Boolean, val length: Double?)
    private var prepared: Prepared? = null
    private var preparedFor: UUID? = null
    private var analysedFor: UUID? = null
    private var plan: MixPlan? = null
    private var grids: Pair<BeatGrid, BeatGrid>? = null
    private var crossing = false

    private val smart by lazy { SmartShuffle() }
    private var filling = false

    // region Start

    fun load(app: Context) {
        context = app
        store = File(app.filesDir, "queue.json")
        if (DevilApp.startFailure != null) return
        EqualizerState.set(Settings.bands)
        setBestQuality(Settings.bestQuality)
        speed = Settings.speed
        deck = makeDeck(); spare = makeDeck()
        restore()
    }

    private fun makeDeck(): ExoPlayer {
        val renderers = object : DefaultRenderersFactory(context) {
            override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioOutputPlaybackParams: Boolean): AudioSink =
                DefaultAudioSink.Builder(context).setAudioProcessors(arrayOf<AudioProcessor>(Equalizer())).build()
        }
        val player = ExoPlayer.Builder(context, renderers)
            .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(20_000, 60_000, 500, 1_500).build())
            // The focus is asked for once for both decks (below), so that they never take it from each other.
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), false)
            .setHandleAudioBecomingNoisy(true)
            .setWakeMode(C.WAKE_MODE_NETWORK)
            .build()
        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) { if (player === deck) stateChanged(state) }
            override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
                if (player !== deck) return
                // The headphones were pulled out, or the system stopped the sound.
                if (!playWhenReady && reason != Player.PLAY_WHEN_READY_CHANGE_REASON_USER_REQUEST) { wanted = false; if (crossing) spare.pause() }
                playingChanged()
            }
            override fun onPlayerError(error: PlaybackException) { if (player === deck) broken(error) else player.clearMediaItems() }
        })
        return player
    }

    /** The service that keeps the sound alive in the background and shows it in the shade. */
    private fun wakeService() {
        if (controller != null) return
        controller = MediaController.Builder(context, SessionToken(context, ComponentName(context, PlaybackService::class.java))).buildAsync()
    }

    // endregion
    // region Queue

    fun play(items: List<Track>, start: Track) {
        val songs = items.filter { it.isPlayable }
        if (songs.isEmpty()) return
        smart.reset()
        queue = songs
        index = songs.indexOf(start).coerceAtLeast(0)
        shuffle = Shuffle.OFF
        begin()
    }

    fun play(items: List<Track>, shuffled: Boolean) {
        val songs = items.filter { it.isPlayable }
        if (songs.isEmpty()) return
        smart.reset()
        queue = if (shuffled) smartShuffleOrder(songs, false, null) else songs
        index = 0
        shuffle = if (shuffled) Shuffle.ON else Shuffle.OFF
        begin()
    }

    fun playNext(item: Track) {
        if (!item.isPlayable) return
        if (current == null) return play(listOf(item), item)
        queue = queue.toMutableList().also { it.add(index + 1, item) }
        queueChanged()
    }

    fun addToQueue(item: Track) {
        if (!item.isPlayable) return
        if (current == null) return play(listOf(item), item)
        queue = queue + item
        queueChanged()
    }

    fun removeUpNext(place: Int) {
        val at = index + 1 + place
        val item = queue.getOrNull(at) ?: return
        smart.forget(item.id)
        queue = queue.toMutableList().also { it.removeAt(at) }
        queueChanged()
    }

    fun moveUpNext(from: Int, to: Int) {
        val base = index + 1
        if (base + from !in queue.indices || base + to !in queue.indices || from == to) return
        queue = queue.toMutableList().also { it.add(base + to, it.removeAt(base + from)) }
        queueChanged()
    }

    fun jump(place: Int) {
        val target = index + 1 + place
        if (target !in queue.indices) return
        index = target
        begin()
    }

    /** The shade and media buttons name songs by their place in the queue. */
    fun select(place: Int, seconds: Double) {
        if (place !in queue.indices) return
        if (place == index) { seek(seconds); return }
        index = place
        begin(seconds)
    }

    private fun queueChanged() {
        forgetPrepared()
        keep()
        onChange()
    }

    // endregion
    // region Controls

    fun toggle() = if (wanted) pause() else resume()

    fun resume() {
        if (current == null) return
        when (phase) {
            Phase.Idle, is Phase.Failed -> begin(startAt)
            Phase.Loading -> { wanted = true; playingChanged() }
            Phase.Ready -> {
                if (!takeFocus()) return
                wanted = true
                wakeService()
                deck.play()
                if (crossing) spare.play()
                tick()
            }
        }
    }

    fun pause() {
        wanted = false
        deck.pause()
        if (crossing) spare.pause()
        playingChanged()
        keep()
    }

    fun next() {
        if (index + 1 < queue.size) index++ else if (repeat == Repeat.ALL && queue.isNotEmpty()) index = 0 else return
        begin()
    }

    fun previous() {
        if (queue.isEmpty()) return
        if (position > 3 || index == 0) return seek(0.0)
        index--
        begin()
    }

    fun seek(seconds: Double) {
        val target = max(0.0, if (length > 0) min(seconds, length - 0.5) else seconds)
        plan?.let { if (target > it.startAt) plan = null }
        if (phase == Phase.Ready) deck.seekTo((target * 1000).toLong()) else startAt = target
        jumps++
        onChange()
    }

    /** Off, shuffle, then smart shuffle (when it is on in the sound settings), then off. */
    fun cycleShuffle() {
        val head = queue.take(index + 1); val rest = upNext
        when {
            shuffle == Shuffle.OFF -> {
                shuffle = Shuffle.ON
                if (rest.isNotEmpty()) queue = head + smartShuffleOrder(rest, false, null)
            }
            shuffle == Shuffle.ON && Settings.smartEnabled -> {
                shuffle = Shuffle.SMART
                if (rest.isNotEmpty()) queue = head + smartShuffleOrder(rest, Settings.dj, current?.let { songTempo(it.id) })
                fillRecommendations()
            }
            else -> {
                shuffle = Shuffle.OFF
                val taken = smart.reset().toSet()
                if (taken.isNotEmpty()) queue = head + rest.filter { it.id !in taken }
            }
        }
        queueChanged()
    }

    fun cycleRepeat() {
        repeat = when (repeat) { Repeat.OFF -> Repeat.ALL; Repeat.ALL -> Repeat.ONE; Repeat.ONE -> Repeat.OFF }
        queueChanged()
    }

    fun changeSpeed(rate: Double) {
        speed = Math.round(rate.coerceIn(0.5, 2.0) * 20) / 20.0
        Settings.speed = speed
        if (!crossing) deck.playbackParameters = PlaybackParameters(speed.toFloat())
        jumps++
        onChange()
    }

    /** Minutes from now (0 turns it off), or the end of the song. The last half minute fades out. */
    fun sleepIn(minutes: Int, endOfSong: Boolean = false) {
        sleeping?.cancel()
        sleepFactor = 1f
        applyVolume()
        if (endOfSong) { sleep = Sleep.EndOfSong; forgetPrepared(); return }
        if (minutes <= 0) { sleep = Sleep.Off; return }
        val end = SystemClock.elapsedRealtime() + minutes * 60_000L
        sleep = Sleep.At(end)
        sleeping = DevilApp.scope.launch {
            while (true) {
                delay(1000)
                val left = end - SystemClock.elapsedRealtime()
                sleepFactor = sleepDim(left.toDouble()).toFloat()
                applyVolume()
                if (left <= 0) { pause(); sleep = Sleep.Off; sleepFactor = 1f; applyVolume(); break }
            }
        }
    }

    private fun applyVolume() { if (!crossing) deck.volume = sleepFactor }

    // endregion
    // region Focus

    private val audio by lazy { context.getSystemService(Context.AUDIO_SERVICE) as AudioManager }
    private var resumeAfterCall = false
    private var focused = false
    private val focus by lazy {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
            .setAudioAttributes(SystemAudio.Builder().setUsage(SystemAudio.USAGE_MEDIA).setContentType(SystemAudio.CONTENT_TYPE_MUSIC).build())
            .setOnAudioFocusChangeListener { change ->
                when (change) {
                    AudioManager.AUDIOFOCUS_LOSS -> { focused = false; resumeAfterCall = false; pause() }
                    AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> { val was = wanted; pause(); resumeAfterCall = was }
                    AudioManager.AUDIOFOCUS_GAIN -> { focused = true; if (resumeAfterCall) { resumeAfterCall = false; resume() } }
                }
            }
            .build()
    }

    private fun takeFocus(): Boolean {
        resumeAfterCall = false
        if (!focused) focused = audio.requestAudioFocus(focus) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return focused
    }

    // endregion
    // region Loading

    /** Starts the current song from `seconds`. */
    private fun begin(seconds: Double = 0.0) {
        val song = current ?: return
        report(completed = false)
        cancelFade()
        token = UUID.randomUUID()
        val mine = token
        loading?.cancel(); reading?.cancel()
        deck.stop(); deck.clearMediaItems()
        wanted = takeFocus()
        wakeService()
        phase = Phase.Loading
        offline = false
        startAt = seconds
        length = song.durationSeconds?.toDouble() ?: 0.0
        words = Words.Idle
        refreshed = false
        notice = null
        forgetPrepared()
        paint(song)
        jumps++
        playingChanged()
        keep()
        loading = DevilApp.scope.launch { open(song, mine) }
    }

    private suspend fun open(first: Track, mine: UUID) {
        var song = first
        if (song.needsMatch) {
            val found = try { Core.match(song) } catch (error: Exception) {
                if (error is CancellationException) throw error
                if (token == mine) fail(Core.words(error), error is CoreException.Limited)
                return
            }
            if (token != mine) return
            if (found == null) return fail(t("This song was not found on YouTube Music"))
            song = found
            queue = queue.toMutableList().also { it[index] = found }
            found.durationSeconds?.let { length = it.toDouble() }
            paint(found)
        }
        resolve(song, mine, refresh = false)
    }

    private suspend fun resolve(song: Track, mine: UUID, refresh: Boolean) {
        if (song.isLocal) {
            val file = LocalFiles.file(song.id) ?: return fail(t("This file is no longer on this phone"))
            useLength(LocalFiles.song(song.id)?.seconds)
            // A file that broke while playing will not play better the second time.
            return if (refresh) fail(t("Could not play this song")) else start(song, Uri.fromFile(file).toString(), saved = true)
        }
        if (!refresh) Downloads.file(song.id)?.let { file ->
            useLength(Downloads.seconds(song.id))
            return start(song, Uri.fromFile(file).toString(), saved = true)
        }
        try {
            val found = Core.audio(song.id, refresh)
            if (token != mine) return
            useLength(found.durationMs?.let { it.toDouble() / 1000 })
            start(song, found.url, saved = false)
        } catch (error: Exception) {
            if (error is CancellationException) throw error
            if (token != mine || error is CoreException.Cancelled) return
            fail(Core.words(error), error is CoreException.Limited)
        }
    }

    private fun useLength(seconds: Double?) { if (seconds != null && seconds.isFinite() && seconds > 1) length = seconds }

    private fun start(song: Track, from: String, saved: Boolean) {
        address = from
        deck.playbackParameters = PlaybackParameters(speed.toFloat())
        deck.volume = sleepFactor
        deck.setMediaItem(MediaSource.fromUri(from), (startAt * 1000).toLong())
        deck.prepare()
        deck.playWhenReady = wanted
        began(song, saved)
    }

    /** What every song that starts shares: the phase, Recently played, statistics and smart shuffle. */
    private fun began(song: Track, saved: Boolean) {
        phase = Phase.Ready
        offline = saved
        listening = song
        furthest = startAt
        failuresInRow = 0
        jumps++
        Library.played(song)
        if (shuffle == Shuffle.SMART) smartStarted(song)
        readWords()
        playingChanged()
        tick()
    }

    private fun fail(message: String, limited: Boolean = false) {
        phase = Phase.Failed(message)
        Log.w(TAG, "could not play ${current?.id}: $message")
        playingChanged()
        // On to the next song after a moment, unless YouTube asked to wait (then every song would fail the same way).
        failuresInRow++
        if (limited || failuresInRow >= 3 || !hasNext || !wanted) { wanted = false; playingChanged(); return }
        val mine = token
        notice = t("Skipping to the next song\u2026")
        DevilApp.scope.launch { delay(2500); if (token == mine && phase is Phase.Failed) next() }
    }

    private fun broken(error: PlaybackException) {
        val song = current ?: return
        Log.w(TAG, "the player stopped ${song.id}: ${error.errorCodeName}", error)
        cancelFade()
        if (refreshed) return fail(t("Could not play this song"))
        refreshed = true
        startAt = max(furthest, 0.0)
        phase = Phase.Loading
        playingChanged()
        val mine = token
        loading?.cancel()
        loading = DevilApp.scope.launch { resolve(song, mine, refresh = true) }
    }

    private fun stateChanged(state: Int) {
        if (state == Player.STATE_ENDED && phase == Phase.Ready && !crossing) finished()
        else { if (state == Player.STATE_READY && length <= 0 && deck.duration > 0) length = deck.duration / 1000.0; onChange() }
    }

    private fun playingChanged() {
        val now = wanted && phase !is Phase.Failed && phase != Phase.Idle
        if (now != isPlaying) { isPlaying = now; jumps++ }
        onChange()
    }

    private fun finished() {
        report(completed = true)
        if (sleep == Sleep.EndOfSong) {
            sleep = Sleep.Off
            pause(); seek(0.0)
            return
        }
        when {
            repeat == Repeat.ONE -> { listening = current; furthest = 0.0; seek(0.0); deck.play() }
            index + 1 < queue.size -> { index++; begin() }
            repeat == Repeat.ALL -> { index = 0; begin() }
            else -> { pause(); listening = current; furthest = 0.0; seek(0.0) }
        }
    }

    private fun report(completed: Boolean) {
        val song = listening ?: return
        listening = null
        smart.finished(song.id, !completed)
        Library.listened(song, furthest, length, skipped = !completed)
    }

    /** While a song plays: how far it got, and when the next one should come in. */
    private fun tick() {
        if (ticking?.isActive == true) return
        ticking = DevilApp.scope.launch {
            var rounds = 0
            while (isActive && wanted) {
                delay(250)
                if (phase != Phase.Ready || !deck.isPlaying) continue
                val now = position
                if (now > furthest) furthest = now
                if (length > 0) consider(now)
                if (++rounds % 40 == 0) keep()
            }
        }
    }

    // endregion
    // region Crossfade and DJ mix

    /** The next song a transition may start: none with Repeat One, a sleep at the song's end, or an unmatched song. */
    private fun target(): Pair<Int, Track>? {
        if (repeat == Repeat.ONE || sleep == Sleep.EndOfSong) return null
        val at = if (index + 1 < queue.size) index + 1 else if (repeat == Repeat.ALL && queue.size > 1) 0 else return null
        return queue[at].takeIf { it.canFile }?.let { at to it }
    }

    private fun consider(now: Double) {
        if (crossing) return
        val (_, song) = target() ?: return
        val left = length - now
        // Even without a crossfade the next song is made ready ahead, so that it starts without a wait.
        val lead = if (Settings.dj) 95.0 else Settings.crossfade + 20.0
        if (left <= lead) prepareNext(song)
        if (Settings.dj && left <= 90 && length >= 30) analyse()
        val mix = plan
        if (mix != null && Settings.dj && now >= mix.startAt && now <= mix.startAt + 0.6) cross(mix)
        else if (mix == null && Settings.crossfade > 0 && left <= Settings.crossfade && left > 0.5) cross(null)
    }

    private fun prepareNext(song: Track) {
        if (preparedFor == token) return
        preparedFor = token
        val mine = token
        if (song.isLocal) { prepared = LocalFiles.file(song.id)?.let { Prepared(song, Uri.fromFile(it).toString(), true, LocalFiles.song(song.id)?.seconds) }; return }
        Downloads.file(song.id)?.let { prepared = Prepared(song, Uri.fromFile(it).toString(), true, Downloads.seconds(song.id)); return }
        DevilApp.scope.launch {
            try {
                preloadStream(song.id)
                if (token != mine || preparedFor != mine || (!Settings.dj && Settings.crossfade == 0)) return@launch
                val found = Core.audio(song.id)
                if (token == mine && preparedFor == mine) prepared = Prepared(song, found.url, false, found.durationMs?.let { it.toDouble() / 1000 })
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                Log.i(TAG, "next song not prepared: ${Core.words(error)}")
            }
        }
    }

    /** DJ mix: the beat of this song's end and of the next song's start, then the plan (or none: a crossfade). */
    private fun analyse() {
        val from = address ?: return
        val song = current ?: return
        if (analysedFor == token) return
        analysedFor = token
        val mine = token; val whole = length; val config = djAnalysis()
        DevilApp.scope.launch {
            val tail = BeatReader.grid(from, max(0.0, whole - config.tail), min(config.tail, whole), song.id)
            var waited = 0
            while (prepared == null && waited++ < 40 && token == mine) delay(500)
            val next = prepared ?: return@launch
            if (token != mine || tail == null) return@launch
            val head = BeatReader.grid(next.address, 0.0, config.head, next.song.id) ?: return@launch
            if (token != mine || prepared !== next) return@launch
            djMixPlan(tail, head, whole)?.takeIf { position < it.startAt }?.let { plan = it; grids = tail to head }
        }
    }

    private fun cross(mix: MixPlan?) {
        val (at, song) = target() ?: return
        val next = prepared?.takeIf { it.song.id == song.id } ?: return
        val span = mix?.length ?: Settings.crossfade.toDouble()
        if (span <= 0) return
        report(completed = true)
        val beats = grids
        crossing = true
        val outgoing = deck; val incoming = spare
        token = UUID.randomUUID()
        loading?.cancel(); reading?.cancel()
        index = at
        refreshed = false
        notice = null
        words = Words.Idle
        length = next.song.durationSeconds?.toDouble() ?: 0.0
        useLength(next.length)
        address = next.address
        startAt = mix?.inStart ?: 0.0
        forgetPrepared()
        val bend = speed * (mix?.ratio ?: 1.0)
        incoming.volume = 0f
        incoming.playbackParameters = PlaybackParameters(bend.toFloat())
        incoming.setMediaItem(MediaSource.fromUri(next.address), (startAt * 1000).toLong())
        incoming.prepare()
        incoming.play()
        deck = incoming; spare = outgoing
        paint(next.song)
        began(next.song, next.offline)
        keep()
        fading = DevilApp.scope.launch {
            val steps = max(1, (span * 20).toInt())
            for (step in 0..steps) {
                val done = step.toDouble() / steps
                val levels = if (mix != null) djFade(done) else FadeLevels(sin(done * PI / 2), cos(done * PI / 2))
                incoming.volume = levels.incoming.toFloat() * sleepFactor
                outgoing.volume = levels.outgoing.toFloat() * sleepFactor
                // A second in, the next song's beats are put on the current song's (it is still quiet then).
                if (mix != null && beats != null && step == 20) {
                    val inTime = incoming.currentPosition / 1000.0
                    val offset = djBeatOffset(outgoing.currentPosition / 1000.0, beats.first, mix.outPeriod, inTime, beats.second, mix.inPeriod)
                    if (offset.isFinite() && abs(offset) > 0.015) incoming.seekTo((max(0.0, inTime - offset) * 1000).toLong())
                }
                delay((span / steps * 1000).toLong())
            }
            outgoing.stop(); outgoing.clearMediaItems(); outgoing.volume = 1f
            crossing = false
            applyVolume()
            // The next song eases back to its own tempo once the old one is gone.
            if (mix != null) for (step in 1..20) {
                incoming.playbackParameters = PlaybackParameters((bend + (speed - bend) * step / 20).toFloat())
                delay(200)
            }
            jumps++
        }
    }

    /** Stops a running transition (the listener chose another song): the idle deck goes quiet. */
    private fun cancelFade() {
        fading?.cancel(); fading = null
        if (crossing) { spare.stop(); spare.clearMediaItems(); spare.volume = 1f; crossing = false }
        applyVolume()
    }

    private fun forgetPrepared() { prepared = null; preparedFor = null; analysedFor = null; plan = null; grids = null }

    // endregion
    // region Smart shuffle

    private fun own() = queue.count { !smart.isRecommendation(it.id) }

    private fun smartStarted(song: Track) {
        if (smart.started(song.id, own().toUInt(), Settings.smartShare)) DevilApp.scope.launch {
            if (smart.waiting() == 0u) fill()
            if (shuffle != Shuffle.SMART || current == null) return@launch
            val found = smart.take(queue.map { it.id }) ?: return@launch
            queue = queue.toMutableList().also { it.add(index + 1, found) }
            queueChanged()
        } else if (smart.waiting() < 3u) fillRecommendations()
    }

    private fun fillRecommendations() { DevilApp.scope.launch { fill() } }

    /** Recommendations in the spirit of the playlist: the radio of one of its songs, one catalog request at a time. */
    private suspend fun fill() {
        if (filling || shuffle != Shuffle.SMART || own() < 15) return
        val seed = queue.filter { it.isStreamable && !smart.isRecommendation(it.id) }.randomOrNull() ?: return
        filling = true
        try {
            val page = runCatching { Core.page(seed) }.getOrNull() ?: return
            if (shuffle != Shuffle.SMART) return
            val known = queue.mapTo(HashSet()) { it.id }
            smart.offer(page.shelves.flatMap { it.items }.filter { it.isStreamable && it.id !in known }.distinctBy { it.id }.take(12))
        } finally { filling = false }
    }

    // endregion
    // region Cover and words

    private fun paint(song: Track) {
        painting?.cancel()
        painting = DevilApp.scope.launch {
            val picture = Downloads.cover(song.id)?.let { Covers.get(it, 1000) } ?: Covers.get(song.picture, 1000)
            if (current?.id != song.id && current?.title != song.title) return@launch
            cover = picture
            if (picture != null) {
                val (light, soft) = withContext(Dispatchers.Default) { Covers.colours(picture) to Covers.soft(picture) }
                colours = light; softCover = soft
            }
            onChange()
        }
    }

    /** The words; when they are timed by line only, word timing is looked for afterwards and replaces them. */
    fun readWords() {
        val song = current ?: return
        if (words != Words.Idle || phase != Phase.Ready) return
        words = Words.Loading
        val mine = token
        val seconds = if (length > 0) length else song.durationSeconds?.toDouble() ?: 0.0
        val artist = song.artists.firstOrNull() ?: song.artistLine
        reading = DevilApp.scope.launch {
            try {
                val found = lyrics(song.title, artist, seconds)
                if (token != mine) return@launch
                words = if (found == null) Words.Missing else Words.Loaded(found)
                if (found == null || found.instrumental || seconds <= 0 || found.lines.any { it.words.isNotEmpty() }) return@launch
                val timed = runCatching { wordLyrics(song.title, artist, seconds, song.id.takeIf { song.isStreamable }, found.plain, found.lines) }.getOrNull()
                if (token == mine && !timed.isNullOrEmpty()) words = Words.Loaded(Lyrics(timed, found.plain, false))
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                if (token == mine) words = Words.Failed
            }
        }
    }

    // endregion
    // region Kept between starts

    private fun keep() {
        val songs = queue; val at = index; val seconds = position; val mode = shuffle; val again = repeat
        saving?.cancel()
        saving = DevilApp.scope.launch {
            delay(300)
            withContext(Dispatchers.IO) {
                val from = max(0, at - 50)
                val json = JSONObject().put("index", at - from).put("position", seconds).put("shuffle", (mode != Shuffle.OFF)).put("repeat", again.name)
                    .put("songs", JSONArray(songs.subList(min(from, songs.size), min(songs.size, at + 450)).map { it.toJson() }))
                val part = File(store.path + ".part")
                runCatching { part.writeText(json.toString()); part.renameTo(store) }
            }
        }
    }

    private fun restore() {
        val json = runCatching { JSONObject(store.readText()) }.getOrNull() ?: return
        val list = json.optJSONArray("songs") ?: return
        val songs = (0 until list.length()).mapNotNull { trackFrom(list.getJSONObject(it)) }
        if (songs.isEmpty()) return
        queue = songs
        index = json.optInt("index").coerceIn(songs.indices)
        startAt = json.optDouble("position", 0.0).takeIf { it.isFinite() } ?: 0.0
        shuffle = if (json.optBoolean("shuffle")) Shuffle.ON else Shuffle.OFF
        repeat = Repeat.entries.firstOrNull { it.name == json.optString("repeat") } ?: Repeat.OFF
        length = current?.durationSeconds?.toDouble() ?: 0.0
        current?.let { paint(it) }
    }

    // endregion
}
