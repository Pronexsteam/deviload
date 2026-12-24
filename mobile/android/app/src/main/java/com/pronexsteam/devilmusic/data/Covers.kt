package com.pronexsteam.devilmusic.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.util.LruCache
import com.pronexsteam.devilmusic.core.Core
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** Covers: memory, then a folder in the cache, then the network. A cover asked for twice at once is loaded once. */
object Covers {
    private const val DISK_BYTES = 160L * 1024 * 1024
    /** How far the soft cover looks around each point. */
    private const val REACH = 4
    private const val MAX_FILE = 12 * 1024 * 1024
    private val memory = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 6).toInt()) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }
    private val flights = HashMap<String, CompletableDeferred<Bitmap?>>()
    private val lane = Dispatchers.IO.limitedParallelism(6)
    private lateinit var folder: File

    fun load(context: Context) {
        folder = File(context.cacheDir, "covers").apply { mkdirs() }
        Thread({ trim() }, "covers-trim").apply { priority = Thread.MIN_PRIORITY; isDaemon = true }.start()
    }

    private fun key(url: String, pixels: Int) = "$pixels|$url"

    /** The cover when it is already in memory: a row that scrolls back shows it in its first frame. */
    fun ready(url: String, pixels: Int): Bitmap? = memory.get(key(url, pixels))

    suspend fun get(url: String, pixels: Int): Bitmap? {
        if (url.isEmpty()) return null
        val key = key(url, pixels)
        memory.get(key)?.let { return it }
        var mine = false
        val flight = synchronized(flights) { flights.getOrPut(key) { mine = true; CompletableDeferred() } }
        if (!mine) return flight.await()
        var found: Bitmap? = null
        try {
            found = withContext(lane) {
                if (url.startsWith("local:")) LocalFiles.cover(url)?.let { decode(it.readBytes(), pixels) }
                else Core.covers(url, pixels).firstNotNullOfOrNull { address -> bytes(address)?.let { decode(it, pixels) } }
            }?.also { memory.put(key, it) }
        } finally {
            synchronized(flights) { flights.remove(key) }
            flight.complete(found)
        }
        return found
    }

    /** A still of a video in its own shape, `pixels` high. */
    fun readyStill(url: String, pixels: Int): Bitmap? = memory.get(key(url, -pixels))

    suspend fun still(url: String, pixels: Int): Bitmap? {
        if (url.isEmpty()) return null
        return readyStill(url, pixels) ?: withContext(lane) { bytes(url)?.let { decode(it, pixels, whole = true) } }?.also { memory.put(key(url, -pixels), it) }
    }

    suspend fun get(file: File, pixels: Int): Bitmap? = withContext(lane) { runCatching { decode(file.readBytes(), pixels) }.getOrNull() }

    private fun bytes(address: String): ByteArray? {
        val file = File(folder, MessageDigest.getInstance("SHA-1").digest(address.toByteArray()).joinToString("") { "%02x".format(it) })
        if (file.exists()) { file.setLastModified(System.currentTimeMillis()); return runCatching { file.readBytes() }.getOrNull() }
        if (!address.startsWith("https://")) return null
        return runCatching {
            val connection = URL(address).openConnection() as HttpURLConnection
            try {
                connection.connectTimeout = 8000; connection.readTimeout = 12000
                if (connection.responseCode != 200 || connection.contentLengthLong > MAX_FILE) return null
                val data = connection.inputStream.use { it.readBytes() }
                if (data.isEmpty() || data.size > MAX_FILE) return null
                val part = File(folder, file.name + ".part-" + Thread.currentThread().id)
                part.writeBytes(data)
                if (!part.renameTo(file)) part.delete()
                data
            } finally { connection.disconnect() }
        }.getOrNull()
    }

    private fun decode(data: ByteArray, pixels: Int, whole: Boolean = false): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, bounds)
        if (bounds.outWidth <= 0) return null
        var sample = 1
        while (min(bounds.outWidth, bounds.outHeight) / (sample * 2) >= pixels) sample *= 2
        val picture = BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = sample }) ?: return null
        return if (whole) picture else square(picture)
    }

    /** The centre square of a video still: a 4:3 frame holds a 16:9 picture between black bars. */
    private fun square(picture: Bitmap): Bitmap {
        val width = picture.width; val height = picture.height
        if (width <= height * 1.05) return picture
        val inner = if (abs(width.toDouble() / height - 4.0 / 3) < 0.08) width * 9 / 16 else height
        val side = min(width, inner)
        return Bitmap.createBitmap(picture, (width - side) / 2, (height - side) / 2, side, side)
    }

    /** The cover out of focus: a few points of it, smoothed. Drawn over the whole screen it is a soft light. */
    fun soft(picture: Bitmap): Bitmap {
        val side = 48
        val small = Bitmap.createScaledBitmap(picture, side, side, true)
        var from = IntArray(side * side).also { small.getPixels(it, 0, side, 0, 0, side, side) }
        var to = IntArray(side * side)
        // Three passes of a plain mean, along and across, are as smooth as a real lens.
        repeat(3) {
            for (across in listOf(false, true)) {
                for (y in 0 until side) for (x in 0 until side) {
                    var r = 0; var g = 0; var b = 0
                    for (step in -REACH..REACH) {
                        val pixel = if (across) from[(y + step).coerceIn(0, side - 1) * side + x] else from[y * side + (x + step).coerceIn(0, side - 1)]
                        r += Color.red(pixel); g += Color.green(pixel); b += Color.blue(pixel)
                    }
                    to[y * side + x] = Color.rgb(r / (REACH * 2 + 1), g / (REACH * 2 + 1), b / (REACH * 2 + 1))
                }
                from = to.also { to = from }
            }
        }
        return Bitmap.createBitmap(from, side, side, Bitmap.Config.ARGB_8888)
    }

    private fun trim() {
        val files = folder.listFiles()?.sortedByDescending { it.lastModified() } ?: return
        var sum = 0L
        for (file in files) { sum += file.length(); if (sum > DISK_BYTES || ".part-" in file.name) file.delete() }
    }

    /** Three colours of a cover for the light behind the player: its liveliest ones, dark enough for white words. */
    fun colours(picture: Bitmap): List<Int> {
        val small = Bitmap.createScaledBitmap(picture, 24, 24, true)
        val pixels = IntArray(24 * 24).also { small.getPixels(it, 0, 24, 0, 0, 24, 24) }
        class Bin { var weight = 0f; var r = 0f; var g = 0f; var b = 0f }
        val bins = Array(13) { Bin() }
        val hsv = FloatArray(3)
        for (pixel in pixels) {
            Color.colorToHSV(pixel, hsv)
            val grey = hsv[1] < 0.18f || hsv[2] < 0.12f
            val bin = bins[if (grey) 12 else (hsv[0] / 30f).toInt() % 12]
            // Lively colours count for more than the grey around them.
            val weight = if (grey) 0.25f else 0.4f + hsv[1] * hsv[2]
            bin.weight += weight
            bin.r += Color.red(pixel) * weight; bin.g += Color.green(pixel) * weight; bin.b += Color.blue(pixel) * weight
        }
        val found = bins.filter { it.weight > 0f }.sortedByDescending { it.weight }.take(3)
            .map { Color.rgb((it.r / it.weight).toInt(), (it.g / it.weight).toInt(), (it.b / it.weight).toInt()) }
        return List(3) { index -> behindWhite(found[index % found.size], index) }
    }

    private fun behindWhite(colour: Int, index: Int): Int {
        val hsv = FloatArray(3).also { Color.colorToHSV(colour, it) }
        hsv[1] = min(hsv[1] * 1.1f, 0.78f)
        hsv[2] = max(0.26f, min(hsv[2], 0.52f)) * floatArrayOf(1f, 0.8f, 0.5f)[index]
        return Color.HSVToColor(hsv)
    }
}
