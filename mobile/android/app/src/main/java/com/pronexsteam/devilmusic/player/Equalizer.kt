package com.pronexsteam.devilmusic.player

import androidx.annotation.OptIn
import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor
import androidx.media3.common.audio.BaseAudioProcessor
import androidx.media3.common.util.UnstableApi
import com.pronexsteam.devilmusic.core.equalizerCoefficients
import java.nio.ByteBuffer

/** The six peaking filters of the desktop, computed by the core once per change, never on the audio thread. */
object EqualizerState {
    class Table(val gains: List<Double>, val byRate: Map<Int, DoubleArray>)

    @Volatile
    var table = Table(List(6) { 0.0 }, emptyMap())
        private set

    fun set(bands: List<Double>) {
        table = Table(bands, listOf(44_100, 48_000).associateWith { equalizerCoefficients(bands, it.toDouble()).toDoubleArray() })
    }
}

/** The equalizer inside the player's own sound path. It is always in the path, so a change is heard at once. */
@OptIn(UnstableApi::class)
class Equalizer : BaseAudioProcessor() {
    private var known: EqualizerState.Table? = null
    private var filters = DoubleArray(0)
    private var delays = DoubleArray(0)

    override fun onConfigure(inputAudioFormat: AudioProcessor.AudioFormat): AudioProcessor.AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) throw AudioProcessor.UnhandledAudioFormatException(inputAudioFormat)
        return inputAudioFormat
    }

    override fun onFlush(streamMetadata: AudioProcessor.StreamMetadata) { delays.fill(0.0); known = null }
    override fun onReset() { delays = DoubleArray(0); known = null }

    override fun queueInput(input: ByteBuffer) {
        val size = input.remaining()
        if (size == 0) return
        val output = replaceOutputBuffer(size)
        val now = EqualizerState.table
        if (now !== known) {
            known = now
            val rate = now.byRate.keys.minByOrNull { kotlin.math.abs(it - inputAudioFormat.sampleRate) }
            filters = rate?.let { now.byRate[it] } ?: DoubleArray(0)
        }
        val bands = filters.size / 5
        if (bands == 0) { output.put(input); output.flip(); return }
        val channels = inputAudioFormat.channelCount
        if (delays.size != bands * channels * 2) delays = DoubleArray(bands * channels * 2)
        val gain = filters[bands * 5]
        val c = filters; val z = delays
        var channel = 0
        while (input.remaining() >= 2) {
            var x = input.short.toDouble()
            var d = channel * bands * 2
            var k = 0
            for (band in 0 until bands) {
                val y = c[k] * x + z[d]
                z[d] = c[k + 1] * x - c[k + 3] * y + z[d + 1]
                z[d + 1] = c[k + 2] * x - c[k + 4] * y
                x = y; k += 5; d += 2
            }
            output.putShort((x * gain).coerceIn(-32768.0, 32767.0).toInt().toShort())
            if (++channel == channels) channel = 0
        }
        output.flip()
    }
}
