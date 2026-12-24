package com.pronexsteam.devilmusic.data

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.Format
import androidx.media3.common.util.MediaFormatUtil
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.MediaExtractorCompat
import androidx.media3.muxer.BufferInfo
import androidx.media3.muxer.Mp4Muxer
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer

/** Puts a picture and its sound, which YouTube keeps in two files, into one MP4. Nothing is converted. */
@OptIn(UnstableApi::class)
object MediaJoiner {
    /** The mark of a frame that stands by itself is the same number in the reader and in the writer. */
    private const val WHOLE_FRAME = 1

    private class Source(context: Context, file: File, kind: String) {
        val reader = MediaExtractorCompat(context)
        val format: Format
        var track = 0

        init {
            reader.setDataSource(Uri.fromFile(file), 0)
            val place = (0 until reader.trackCount).firstOrNull { reader.getTrackFormat(it).getString("mime").orEmpty().startsWith(kind) }
            checkNotNull(place) { "no $kind in the downloaded file" }
            reader.selectTrack(place)
            format = MediaFormatUtil.createFormatFromMediaFormat(reader.getTrackFormat(place))
        }
    }

    /** `stopped` is asked between samples: true leaves the work unfinished and the answer is false. */
    fun join(context: Context, picture: File, sound: File, output: File, stopped: () -> Boolean): Boolean {
        val sources = ArrayList<Source>(2)
        try {
            sources += Source(context, picture, "video/")
            sources += Source(context, sound, "audio/")
            val muxer = Mp4Muxer.Builder(FileOutputStream(output)).build()
            try {
                for (source in sources) source.track = muxer.addTrack(source.format)
                var buffer = ByteBuffer.allocateDirect(1024 * 1024)
                while (true) {
                    if (stopped()) return false
                    // The earlier sample goes first, so picture and sound lie beside each other in the file.
                    val next = sources.filter { it.reader.sampleTrackIndex >= 0 }.minByOrNull { it.reader.sampleTime } ?: break
                    val reader = next.reader
                    if (reader.sampleSize > buffer.capacity()) buffer = ByteBuffer.allocateDirect((reader.sampleSize * 2).toInt())
                    buffer.clear()
                    val size = reader.readSampleData(buffer, 0)
                    if (size < 0) break
                    buffer.position(0)
                    buffer.limit(size)
                    muxer.writeSampleData(next.track, buffer, BufferInfo(reader.sampleTime, size, reader.sampleFlags and WHOLE_FRAME))
                    reader.advance()
                }
            } finally { muxer.close() }
            return true
        } finally { for (source in sources) source.reader.release() }
    }
}
