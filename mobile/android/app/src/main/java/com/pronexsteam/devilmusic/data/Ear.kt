package com.pronexsteam.devilmusic.data

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pronexsteam.devilmusic.DevilApp
import com.pronexsteam.devilmusic.core.Core
import com.pronexsteam.devilmusic.core.HeardSong
import com.pronexsteam.devilmusic.core.recognizeSong
import com.pronexsteam.devilmusic.player.Playback
import com.pronexsteam.devilmusic.t
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.sqrt

/**
 * "What's playing?": ten seconds from the microphone. The core turns them into a fingerprint here on the phone and
 * sends only that; the sound is dropped at once and is never written anywhere.
 */
object Ear {
    sealed interface State { data object Idle : State; data object Listening : State; data object Asking : State; data class Found(val song: HeardSong) : State; data object Nothing : State; data class Failed(val message: String) : State }
    var state by mutableStateOf<State>(State.Idle)
    /** How loud it is now, 0 to 1. */
    var level by mutableFloatStateOf(0f)
        private set
    private var work: Job? = null
    private var resume = false

    fun listen() {
        work?.cancel()
        state = State.Listening
        // The app's own song would only name itself.
        if (Playback.isPlaying) { resume = true; Playback.pause() }
        work = DevilApp.scope.launch {
            state = try {
                val sound = withContext(Dispatchers.IO) { record() }
                state = State.Asking
                recognizeSong(sound)?.let { State.Found(it) } ?: State.Nothing
            } catch (error: Exception) {
                if (error is CancellationException) throw error
                State.Failed(Core.words(error))
            } finally { level = 0f }
        }
    }

    /** The page closed: the microphone is let go, and the song that was playing goes on. */
    fun stop(goOn: Boolean = true) {
        work?.cancel(); work = null
        state = State.Idle
        if (resume && goOn) Playback.resume()
        resume = false
    }

    // The page asks for the microphone before it calls this.
    @SuppressLint("MissingPermission")
    private fun kotlinx.coroutines.CoroutineScope.record(): ByteArray {
        val rate = 16_000
        val block = ShortArray(1600)
        val room = maxOf(AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT), rate)
        // This source comes without the phone's noise removal, which would take the music for noise.
        val microphone = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, room)
        if (microphone.state != AudioRecord.STATE_INITIALIZED) { microphone.release(); throw IllegalStateException(t("The microphone is busy. Close the app that uses it and try again.")) }
        val sound = ByteArray(rate * 2 * SECONDS)
        var filled = 0
        try {
            microphone.startRecording()
            while (filled < sound.size) {
                ensureActive()
                val got = microphone.read(block, 0, block.size)
                if (got <= 0) throw IllegalStateException(t("The microphone is busy. Close the app that uses it and try again."))
                var sum = 0.0
                for (place in 0 until got) {
                    val value = block[place].toInt()
                    sum += value.toDouble() * value
                    if (filled + 1 < sound.size) { sound[filled++] = value.toByte(); sound[filled++] = (value shr 8).toByte() }
                }
                level = (sqrt(sum / got) / 5000).toFloat().coerceIn(0f, 1f)
            }
        } finally { runCatching { microphone.stop() }; microphone.release() }
        return sound
    }

    const val SECONDS = 10
}
