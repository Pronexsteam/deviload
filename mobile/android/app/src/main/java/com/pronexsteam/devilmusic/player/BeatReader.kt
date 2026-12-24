package com.pronexsteam.devilmusic.player

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import com.pronexsteam.devilmusic.core.BeatGrid
import com.pronexsteam.devilmusic.core.beatGrid
import com.pronexsteam.devilmusic.core.djAnalysis
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlin.coroutines.coroutineContext

/** Decodes a stretch of a song into mono samples at the core's rate, for DJ mix's beat finder. */
object BeatReader {
    suspend fun grid(address: String, from: Double, length: Double, song: String): BeatGrid? = withContext(Dispatchers.IO.limitedParallelism(1)) {
        val rate = djAnalysis().sampleRate
        val samples = runCatching { decode(address, rate, from, length) }.getOrNull() ?: return@withContext null
        if (samples.size <= rate * 4) null else beatGrid(samples, from, song)
    }

    private suspend fun decode(address: String, rate: Double, from: Double, length: Double): List<Float>? {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(address)
            val track = (0 until extractor.trackCount).firstOrNull { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true } ?: return null
            val format = extractor.getTrackFormat(track)
            extractor.selectTrack(track)
            if (from > 0) extractor.seekTo((from * 1_000_000).toLong(), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!).apply { configure(format, null, null, 0); start() }
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            var source = format.getInteger(MediaFormat.KEY_SAMPLE_RATE).toDouble()
            val wanted = (length * rate).toInt()
            val out = ArrayList<Float>(wanted)
            val info = MediaCodec.BufferInfo()
            var fed = false
            // Each sample out is the mean of the samples in that fall on it: enough of a filter for finding beats.
            var sum = 0.0; var count = 0; var next = 0
            while (out.size < wanted) {
                coroutineContext.ensureActive()
                if (!fed) {
                    val slot = codec.dequeueInputBuffer(5_000)
                    if (slot >= 0) {
                        val size = extractor.readSampleData(codec.getInputBuffer(slot)!!, 0)
                        if (size < 0) { codec.queueInputBuffer(slot, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); fed = true }
                        else { codec.queueInputBuffer(slot, 0, size, extractor.sampleTime, 0); extractor.advance() }
                    }
                }
                val slot = codec.dequeueOutputBuffer(info, 5_000)
                if (slot == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                    channels = codec.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    source = codec.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE).toDouble()
                    if (codec.outputFormat.containsKey(MediaFormat.KEY_PCM_ENCODING) && codec.outputFormat.getInteger(MediaFormat.KEY_PCM_ENCODING) != AudioFormat.ENCODING_PCM_16BIT) return null
                } else if (slot >= 0) {
                    val shorts = codec.getOutputBuffer(slot)!!.also { it.position(info.offset); it.limit(info.offset + info.size) }.order(java.nio.ByteOrder.nativeOrder()).asShortBuffer()
                    val start = info.presentationTimeUs / 1e6
                    val frames = shorts.remaining() / channels
                    for (frame in 0 until frames) {
                        var value = 0f
                        for (channel in 0 until channels) value += shorts.get()
                        val at = ((start + frame / source - from) * rate).toInt()
                        if (at < 0) continue
                        if (at != next && count > 0) {
                            val mean = (sum / count).toFloat()
                            while (next < at && out.size < wanted) { out.add(mean); next++ }
                            sum = 0.0; count = 0
                        }
                        next = maxOf(next, at)
                        sum += value / channels / 32768f; count++
                    }
                    codec.releaseOutputBuffer(slot, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
            return out
        } finally {
            runCatching { codec?.stop() }
            codec?.release()
            extractor.release()
        }
    }
}
